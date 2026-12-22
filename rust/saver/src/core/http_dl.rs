//! Multi-connection HTTP downloads with pause and resume.
//!
//! The file is split into fixed-size chunks; several connections pull chunks
//! from a shared queue and write them in place. Finished chunks are recorded
//! in a small state file next to the download, so a paused or interrupted
//! download continues where it stopped.

use super::net::{dl_client, send, status_error, with_headers, NetError};
use super::progress::Ctl;
use crate::core::lock;
use anyhow::{anyhow, bail, Result};
use futures::StreamExt;
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;
use std::io::{Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
struct State {
    total: u64,
    chunk: u64,
    done: Vec<bool>,
}

fn chunk_size(total: u64) -> u64 {
    // ~10 MB keeps YouTube from throttling; smaller chunks resume more precisely.
    if total > 1 << 30 {
        8 << 20
    } else {
        4 << 20
    }
}

const WORKERS: usize = 6;

fn state_path(dest: &Path) -> PathBuf {
    PathBuf::from(format!("{}.state", dest.display()))
}

fn load_state(dest: &Path) -> Option<State> {
    let s = std::fs::read_to_string(state_path(dest)).ok()?;
    let st: State = serde_json::from_str(&s).ok()?;
    let meta = std::fs::metadata(dest).ok()?;
    (meta.len() == st.total).then_some(st)
}

fn save_state(dest: &Path, st: &State) {
    // What counts as done has to be on the disk, also when the power goes.
    let flushed = std::fs::OpenOptions::new()
        .write(true)
        .open(dest)
        .and_then(|f| f.sync_data());
    if flushed.is_err() {
        return;
    }
    let tmp = PathBuf::from(format!("{}.state.tmp", dest.display()));
    if let Ok(s) = serde_json::to_string(st) {
        if std::fs::write(&tmp, s).is_ok() {
            let _ = std::fs::rename(&tmp, state_path(dest));
        }
    }
}

/// What the first response told us about the resource.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RemoteInfo {
    pub total: Option<u64>,
    pub ranges: bool,
}

pub fn parse_content_range(v: &str) -> Option<u64> {
    // "bytes 0-0/12345"
    let total = v.rsplit('/').next()?.trim();
    total.parse().ok()
}

/// Download `url` into `dest`. Resumes from `dest`'s state file if present.
pub async fn download(
    url: &str,
    headers: &[(String, String)],
    dest: &Path,
    size_hint: Option<u64>,
    ctl: &Ctl,
) -> Result<()> {
    if let Some(st) = load_state(dest) {
        match parallel(url, headers, dest, st, ctl).await {
            // Never put halves of two files together: begin again.
            Err(e) if matches!(e.downcast_ref::<NetError>(), Some(NetError::Changed)) => {
                let _ = std::fs::remove_file(state_path(dest));
            }
            r => return r,
        }
    }

    // First request doubles as a probe: ask for everything from byte 0.
    let ask = with_headers(dl_client().get(url), headers)
        .header("Range", "bytes=0-")
        .header("Accept-Encoding", "identity");
    let resp = send(ask, &ctl.cancel).await?;
    let status = resp.status().as_u16();
    if !(200..300).contains(&status) {
        bail!(status_error(status));
    }
    let ranges = status == 206;
    let total = if ranges {
        resp.headers()
            .get("content-range")
            .and_then(|v| v.to_str().ok())
            .and_then(parse_content_range)
    } else {
        resp.content_length()
    }
    .or(size_hint);

    match total {
        Some(total) if ranges && total > chunk_size(total) => {
            drop(resp);
            let chunk = chunk_size(total);
            let n = total.div_ceil(chunk) as usize;
            let st = State {
                total,
                chunk,
                done: vec![false; n],
            };
            let f = std::fs::OpenOptions::new()
                .create(true)
                .write(true)
                .truncate(true)
                .open(dest)?;
            f.set_len(total)?;
            drop(f);
            save_state(dest, &st);
            parallel(url, headers, dest, st, ctl).await
        }
        _ => {
            if let Some(t) = total {
                ctl.counter.set_total(t);
            }
            single(resp, dest, ctl).await
        }
    }
}

async fn single(resp: reqwest::Response, dest: &Path, ctl: &Ctl) -> Result<()> {
    let mut f = std::fs::File::create(dest)?;
    ctl.counter.set_done(0);
    let mut stream = resp.bytes_stream();
    loop {
        tokio::select! {
            _ = ctl.cancel.cancelled() => bail!(NetError::Stopped),
            next = stream.next() => match next {
                Some(chunk) => {
                    let chunk = chunk?;
                    f.write_all(&chunk)?;
                    ctl.counter.add(chunk.len() as u64);
                }
                None => break,
            }
        }
    }
    f.flush()?;
    let len = f.metadata()?.len();
    let total = ctl.counter.total();
    if total > 0 && len < total {
        bail!("connection closed early ({len} of {total} bytes)");
    }
    ctl.counter.set_total(len);
    Ok(())
}

async fn parallel(url: &str, headers: &[(String, String)], dest: &Path, st: State, ctl: &Ctl) -> Result<()> {
    ctl.counter.set_total(st.total);
    let already: u64 = st
        .done
        .iter()
        .enumerate()
        .filter(|(_, d)| **d)
        .map(|(i, _)| chunk_len(&st, i))
        .sum();
    ctl.counter.set_done(already);

    let queue: VecDeque<usize> = st
        .done
        .iter()
        .enumerate()
        .filter(|(_, d)| !**d)
        .map(|(i, _)| i)
        .collect();
    if queue.is_empty() {
        let _ = std::fs::remove_file(state_path(dest));
        return Ok(());
    }
    let workers = WORKERS.min(queue.len());
    let queue = Arc::new(Mutex::new(queue));
    let state = Arc::new(Mutex::new(st));
    let failure: Arc<Mutex<Option<anyhow::Error>>> = Arc::new(Mutex::new(None));
    let stop = ctl.cancel.child_token();

    let saver = {
        let state = state.clone();
        let dest = dest.to_path_buf();
        let stop = stop.clone();
        tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = stop.cancelled() => break,
                    _ = tokio::time::sleep(Duration::from_secs(2)) => {
                        let snapshot = lock(&state).clone();
                        save_state(&dest, &snapshot);
                    }
                }
            }
        })
    };

    let mut tasks = Vec::new();
    for _ in 0..workers {
        let queue = queue.clone();
        let state = state.clone();
        let failure = failure.clone();
        let stop = stop.clone();
        let ctl = ctl.clone();
        let url = url.to_string();
        let headers = headers.to_vec();
        let dest = dest.to_path_buf();
        let total = lock(&state).total;
        tasks.push(tokio::spawn(async move {
            let mut file = match std::fs::OpenOptions::new().write(true).open(&dest) {
                Ok(f) => f,
                Err(e) => {
                    *lock(&failure) = Some(e.into());
                    stop.cancel();
                    return;
                }
            };
            loop {
                let Some(idx) = lock(&queue).pop_front() else {
                    break;
                };
                let (start, len) = {
                    let st = lock(&state);
                    (idx as u64 * st.chunk, chunk_len(&st, idx))
                };
                match fetch_chunk(&url, &headers, &mut file, (start, len, total), &ctl, &stop).await {
                    Ok(()) => lock(&state).done[idx] = true,
                    Err(e) => {
                        lock(&queue).push_front(idx);
                        let stopped = e
                            .downcast_ref::<NetError>()
                            .is_some_and(|n| matches!(n, NetError::Stopped));
                        if !stopped {
                            let mut f = lock(&failure);
                            if f.is_none() {
                                *f = Some(e);
                            }
                        }
                        stop.cancel();
                        break;
                    }
                }
            }
        }));
    }
    for t in tasks {
        let _ = t.await;
    }
    stop.cancel();
    let _ = saver.await;
    let snapshot = lock(&state).clone();
    if let Some(e) = lock(&failure).take() {
        save_state(dest, &snapshot);
        return Err(e);
    }
    if snapshot.done.iter().all(|d| *d) {
        let _ = std::fs::remove_file(state_path(dest));
        Ok(())
    } else {
        save_state(dest, &snapshot);
        Err(anyhow!(NetError::Stopped))
    }
}

fn chunk_len(st: &State, idx: usize) -> u64 {
    let start = idx as u64 * st.chunk;
    st.chunk.min(st.total - start)
}

async fn fetch_chunk(
    url: &str,
    headers: &[(String, String)],
    file: &mut std::fs::File,
    (start, len, total): (u64, u64, u64),
    ctl: &Ctl,
    stop: &tokio_util::sync::CancellationToken,
) -> Result<()> {
    let mut attempt = 0u32;
    loop {
        attempt += 1;
        let mut written = 0u64;
        let res: Result<()> = async {
            let ask = with_headers(dl_client().get(url), headers)
                .header("Range", format!("bytes={}-{}", start, start + len - 1))
                .header("Accept-Encoding", "identity");
            let resp = send(ask, stop).await?;
            let status = resp.status().as_u16();
            if status != 206 {
                bail!(status_error(status));
            }
            let now = resp
                .headers()
                .get("content-range")
                .and_then(|v| v.to_str().ok())
                .and_then(parse_content_range);
            if now.is_some_and(|n| n != total) {
                bail!(NetError::Changed);
            }
            file.seek(SeekFrom::Start(start))?;
            let mut stream = resp.bytes_stream();
            loop {
                tokio::select! {
                    _ = stop.cancelled() => bail!(NetError::Stopped),
                    next = stream.next() => match next {
                        Some(b) => {
                            let b = b?;
                            let take = (b.len() as u64).min(len - written);
                            file.write_all(&b[..take as usize])?;
                            written += take;
                            ctl.counter.add(take);
                            if written >= len { break; }
                        }
                        None => break,
                    }
                }
            }
            if written < len {
                bail!("chunk ended early");
            }
            Ok(())
        }
        .await;
        match res {
            Ok(()) => return Ok(()),
            Err(e) => {
                ctl.counter.sub(written);
                let fatal = match e.downcast_ref::<NetError>() {
                    Some(NetError::Stopped | NetError::Expired(_) | NetError::Changed) => true,
                    Some(NetError::Status(c)) => *c == 404 || *c == 416,
                    None => false,
                };
                if fatal || attempt >= 6 {
                    return Err(e);
                }
                tokio::select! {
                    _ = stop.cancelled() => bail!(NetError::Stopped),
                    _ = tokio::time::sleep(Duration::from_millis(400 * 2u64.pow(attempt.min(5)))) => {}
                }
            }
        }
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::core::testserver::{serve, Behavior};

    #[test]
    fn content_range() {
        assert_eq!(parse_content_range("bytes 0-0/12345"), Some(12345));
        assert_eq!(parse_content_range("bytes 0-0/*"), None);
    }

    fn data(n: usize) -> Vec<u8> {
        (0..n).map(|i| (i * 31 % 251) as u8).collect()
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn parallel_download_matches_source() {
        let body = data(9 * 1024 * 1024 + 123);
        let srv = serve(body.clone(), Behavior::default()).await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        let ctl = Ctl::new();
        download(&srv.url("/f"), &[], &dest, None, &ctl).await.unwrap();
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        assert_eq!(ctl.counter.done(), body.len() as u64);
        assert!(!state_path(&dest).exists());
        assert!(srv.requests() >= 4, "used several connections");
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn no_range_support_streams_once() {
        let body = data(300_000);
        let srv = serve(
            body.clone(),
            Behavior {
                no_ranges: true,
                ..Default::default()
            },
        )
        .await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        let ctl = Ctl::new();
        download(&srv.url("/f"), &[], &dest, None, &ctl).await.unwrap();
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        assert_eq!(srv.requests(), 1);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn resumes_after_pause() {
        // 10 chunks over 6 connections: once more than 6 chunks' worth has
        // arrived, at least one chunk must be complete.
        let body = data(40 * 1024 * 1024);
        let srv = serve(
            body.clone(),
            Behavior {
                drip_ms: 4,
                ..Default::default()
            },
        )
        .await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        let ctl = Ctl::new();
        let c2 = ctl.clone();
        let pauser = tokio::spawn(async move {
            while c2.counter.done() < 30 * 1024 * 1024 {
                tokio::time::sleep(Duration::from_millis(5)).await;
            }
            c2.cancel.cancel();
        });
        let r = download(&srv.url("/f"), &[], &dest, None, &ctl).await;
        pauser.await.unwrap();
        assert!(r.is_err());
        assert!(state_path(&dest).exists());
        let st = load_state(&dest).unwrap();
        assert!(st.done.iter().any(|d| *d), "some chunks finished before pause");
        let before = srv.requests();
        let ctl2 = Ctl::new();
        download(&srv.url("/f"), &[], &dest, None, &ctl2).await.unwrap();
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        let finished_first = st.done.iter().filter(|d| **d).count();
        assert!(
            srv.requests() - before <= st.done.len() - finished_first,
            "did not refetch finished chunks"
        );
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_server_that_does_not_answer_can_be_left_at_once() {
        let body = data(9 * 1024 * 1024);
        let srv = serve(
            body.clone(),
            Behavior {
                delay_ms: 30_000,
                ..Default::default()
            },
        )
        .await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        let begun = State {
            total: body.len() as u64,
            chunk: 4 << 20,
            done: vec![true, false, false],
        };
        std::fs::write(&dest, &body).unwrap();
        for state in [None, Some(&begun)] {
            if let Some(s) = state {
                save_state(&dest, s);
            }
            let ctl = Ctl::new();
            let c2 = ctl.clone();
            tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(100)).await;
                c2.cancel.cancel();
            });
            let from = std::time::Instant::now();
            let e = download(&srv.url("/f"), &[], &dest, None, &ctl)
                .await
                .unwrap_err();
            assert!(matches!(e.downcast_ref::<NetError>(), Some(NetError::Stopped)));
            assert!(from.elapsed() < Duration::from_secs(5));
            assert_eq!(load_state(&dest).as_ref(), state, "what was there still counts");
        }
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn a_file_that_changed_meanwhile_starts_again() {
        let (old, new) = (data(9 * 1024 * 1024), data(10 * 1024 * 1024 + 7));
        let srv = serve(new.clone(), Behavior::default()).await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        std::fs::write(&dest, vec![0xee; old.len()]).unwrap();
        save_state(
            &dest,
            &State {
                total: old.len() as u64,
                chunk: 4 << 20,
                done: vec![true, true, false],
            },
        );
        download(&srv.url("/f"), &[], &dest, None, &Ctl::new())
            .await
            .unwrap();
        assert!(std::fs::read(&dest).unwrap() == new);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn retries_flaky_chunks_and_reports_expired() {
        let body = data(12 * 1024 * 1024);
        let srv = serve(
            body.clone(),
            Behavior {
                fail_every: 3,
                ..Default::default()
            },
        )
        .await;
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("f.bin");
        download(&srv.url("/f"), &[], &dest, None, &Ctl::new())
            .await
            .unwrap();
        assert_eq!(std::fs::read(&dest).unwrap(), body);

        let srv = serve(
            body,
            Behavior {
                status: Some(403),
                ..Default::default()
            },
        )
        .await;
        let err = download(&srv.url("/f"), &[], &dir.path().join("g.bin"), None, &Ctl::new())
            .await
            .unwrap_err();
        assert!(matches!(
            err.downcast_ref::<NetError>(),
            Some(NetError::Expired(403))
        ));
    }
}
