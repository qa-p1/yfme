//! Files for players and pages, on this device only: `http://127.0.0.1:<port>/<token>/<root>/<name>`. It
//! answers ranges, and waits for the pieces that are not here yet, asking for those first. Hidden files are
//! opened piece by piece in memory.
use crate::files::PIECE;
use crate::hidden;
use crate::moves::Mover;
use crate::seal::{plain_size, unseal, Seal, PLAIN};
use crate::thing::mime_of;
use crate::{hex, link, Result};
use axum::body::{Body, Bytes};
use axum::extract::{Path, State};
use axum::http::{header, HeaderMap, HeaderValue, Method, StatusCode};
use axum::response::{IntoResponse, Response};
use futures_core::Stream;
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::Duration;
use tokio::sync::mpsc;

/// How long a reader waits for a piece. Players ask again by themselves.
const WAIT: Duration = Duration::from_secs(60);
/// Pieces asked for ahead of the reader.
const AHEAD: u64 = 3;

pub struct Server {
    pub port: u16,
    pub token: String,
    task: tokio::task::JoinHandle<()>,
}

impl Drop for Server {
    fn drop(&mut self) {
        self.task.abort();
    }
}

struct App {
    mover: Mover,
    seal: Arc<Seal>,
    token: String,
}

impl Server {
    pub async fn start(mover: Mover, seal: Arc<Seal>) -> Result<Server> {
        let token = hex(&rand::random::<[u8; 16]>());
        let app = Arc::new(App {
            mover,
            seal,
            token: token.clone(),
        });
        let l = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await?;
        let port = l.local_addr()?.port();
        let r = axum::Router::new()
            .route("/{token}/{root}/{*name}", axum::routing::any(give))
            .fallback(nothing)
            .with_state(app);
        let task = tokio::spawn(async move {
            if let Err(e) = axum::serve(l, r).await {
                log::warn!("serve: {e}");
            }
        });
        Ok(Server { port, token, task })
    }
}

async fn nothing() -> StatusCode {
    StatusCode::FORBIDDEN
}

/// The bytes of a file as its reader sees them.
struct Reader {
    mover: Mover,
    root: String,
    size: u64,
    /// The key and what one sealed piece holds, for a hidden file.
    key: Option<[u8; 32]>,
    step: u64,
}

impl Reader {
    fn open(app: &App, root: &str) -> Result<Reader> {
        let files = &app.mover.node.files;
        let (raw, tree) = match files.known(root)? {
            Some(k) => (k.size, false),
            None => crate::keep::want(files, root)?
                .map(|w| (w.size, w.tree))
                .ok_or(crate::CoreError::Missing)?,
        };
        let hidden = files.log.things_of(root)?.into_iter().any(|t| {
            files
                .log
                .get(&t, "sealed")
                .ok()
                .flatten()
                .is_some_and(|v| !v.is_null())
        });
        let key = if hidden && !tree {
            Some(hidden::key_for(files, &app.seal, root)?)
        } else {
            None
        };
        let (size, step) = if key.is_some() {
            (plain_size(raw), PLAIN as u64)
        } else {
            (raw, PIECE as u64)
        };
        Ok(Reader {
            mover: app.mover.clone(),
            root: root.into(),
            size,
            key,
            step,
        })
    }

    async fn piece(&self, i: u64) -> Result<Vec<u8>> {
        let files = self.mover.node.files.clone();
        let last = self.size.div_ceil(self.step).max(1) - 1;
        let until = tokio::time::Instant::now() + WAIT;
        loop {
            let more = self.mover.arrived.notified();
            tokio::pin!(more);
            more.as_mut().enable();
            if files.has_piece(&self.root, i)? {
                break;
            }
            let next: Vec<u64> = (i..=(i + AHEAD).min(last))
                .filter(|n| !files.has_piece(&self.root, *n).unwrap_or(false))
                .collect();
            self.mover.need(&self.root, &next)?;
            let now = tokio::time::Instant::now();
            if now > until {
                return Err(crate::CoreError::Missing);
            }
            let _ = tokio::time::timeout(Duration::from_secs(5), more).await;
        }
        let (root, key) = (self.root.clone(), self.key);
        tokio::task::spawn_blocking(move || {
            let b = files.piece(&root, i)?;
            match key {
                Some(k) => unseal(&k, &b, &i.to_be_bytes()),
                None => Ok(b),
            }
        })
        .await
        .map_err(link)?
    }
}

struct Pieces(mpsc::Receiver<std::io::Result<Bytes>>);

impl Stream for Pieces {
    type Item = std::io::Result<Bytes>;
    fn poll_next(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        self.0.poll_recv(cx)
    }
}

/// `bytes=0-99`, `bytes=100-`, `bytes=-100`. Several ranges at once are answered with the whole file.
pub fn range(h: Option<&str>, size: u64) -> Option<std::result::Result<(u64, u64), ()>> {
    let r = h?.strip_prefix("bytes=")?;
    if r.contains(',') {
        return None;
    }
    let (a, b) = r.trim().split_once('-')?;
    let out = match (a.trim().parse::<u64>(), b.trim().parse::<u64>()) {
        (Ok(a), Ok(b)) => (a, b.min(size.wrapping_sub(1))),
        (Ok(a), Err(_)) if b.trim().is_empty() => (a, size.wrapping_sub(1)),
        (Err(_), Ok(n)) if a.trim().is_empty() && n > 0 => (size.saturating_sub(n), size.wrapping_sub(1)),
        _ => return None,
    };
    Some(if size == 0 || out.0 >= size || out.0 > out.1 {
        Err(())
    } else {
        Ok(out)
    })
}

async fn give(
    State(app): State<Arc<App>>,
    Path((token, root, name)): Path<(String, String, String)>,
    method: Method,
    h: HeaderMap,
) -> Response {
    if !crate::pair::same(&token, &app.token) {
        return StatusCode::FORBIDDEN.into_response();
    }
    if method != Method::GET && method != Method::HEAD {
        return StatusCode::METHOD_NOT_ALLOWED.into_response();
    }
    if !crate::files::valid_root(&root) {
        return StatusCode::NOT_FOUND.into_response();
    }
    let (a, r) = (app.clone(), root.clone());
    let Ok(Ok(reader)) = tokio::task::spawn_blocking(move || Reader::open(&a, &r)).await else {
        return StatusCode::NOT_FOUND.into_response();
    };
    answer(reader, &name, &method, &h)
}

fn answer(reader: Reader, name: &str, method: &Method, h: &HeaderMap) -> Response {
    let size = reader.size;
    let asked = range(h.get(header::RANGE).and_then(|v| v.to_str().ok()), size);
    let mut out = Response::builder()
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_CONTENT_TYPE_OPTIONS, "nosniff")
        // A page someone sent is only shown, it runs nothing.
        .header(
            header::CONTENT_SECURITY_POLICY,
            "sandbox; default-src 'none'; img-src data:; style-src 'unsafe-inline'",
        )
        .header(header::CONTENT_TYPE, mime_of(name));
    let (from, to) = match asked {
        Some(Err(())) => {
            return out
                .status(StatusCode::RANGE_NOT_SATISFIABLE)
                .header(header::CONTENT_RANGE, format!("bytes */{size}"))
                .body(Body::empty())
                .unwrap_or_default();
        }
        Some(Ok((a, b))) => {
            out = out
                .status(StatusCode::PARTIAL_CONTENT)
                .header(header::CONTENT_RANGE, format!("bytes {a}-{b}/{size}"));
            (a, b + 1)
        }
        None => (0, size),
    };
    out = out.header(header::CONTENT_LENGTH, HeaderValue::from(to - from));
    if *method == Method::HEAD || from == to {
        return out.body(Body::empty()).unwrap_or_default();
    }
    let (tx, rx) = mpsc::channel(2);
    tokio::spawn(async move {
        let mut at = from;
        while at < to {
            let i = at / reader.step;
            // A stopped reader stops the asking.
            let b = tokio::select! {
                b = reader.piece(i) => b,
                _ = tx.closed() => break,
            };
            let b = match b {
                Ok(b) => Bytes::from(b),
                Err(e) => {
                    let _ = tx.send(Err(std::io::Error::other(e.code()))).await;
                    break;
                }
            };
            let start = (at - i * reader.step) as usize;
            let end = ((to - i * reader.step) as usize).min(b.len());
            if start >= end || tx.send(Ok(b.slice(start..end))).await.is_err() {
                break;
            }
            at = i * reader.step + end as u64;
        }
        reader.mover.no_need(&reader.root);
    });
    out.body(Body::from_stream(Pieces(rx))).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::range;

    #[test]
    fn ranges() {
        assert_eq!(range(None, 100), None);
        assert_eq!(range(Some("bytes=0-9"), 100), Some(Ok((0, 9))));
        assert_eq!(range(Some("bytes=90-"), 100), Some(Ok((90, 99))));
        assert_eq!(range(Some("bytes=-5"), 100), Some(Ok((95, 99))));
        assert_eq!(range(Some("bytes=50-500"), 100), Some(Ok((50, 99))));
        assert_eq!(range(Some("bytes=100-"), 100), Some(Err(())));
        assert_eq!(range(Some("bytes=0-"), 0), Some(Err(())));
        assert_eq!(range(Some("bytes=1-2,5-6"), 100), None);
        assert_eq!(range(Some("lines=1"), 100), None);
    }
}
