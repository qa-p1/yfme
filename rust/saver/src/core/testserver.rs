//! Tiny HTTP server for tests: byte ranges, failures, delays, routes.
#![cfg(test)]

use bytes::Bytes;
use futures::StreamExt;
use http_body_util::{combinators::BoxBody, BodyExt, Full, StreamBody};
use hyper::body::Frame;
use hyper::{body::Incoming, Request, Response};
use hyper_util::rt::TokioIo;
use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

#[derive(Clone, Default)]
pub struct Behavior {
    pub no_ranges: bool,
    pub delay_ms: u64,
    /// Fail (500) every n-th request after the first.
    pub fail_every: usize,
    pub status: Option<u16>,
    /// Send bodies in 64 KB pieces with this many ms between them.
    pub drip_ms: u64,
}

type Body = BoxBody<Bytes, std::convert::Infallible>;

fn full(b: Bytes) -> Body {
    BodyExt::boxed(Full::new(b))
}

fn body_of(b: Bytes, drip_ms: u64) -> Body {
    if drip_ms == 0 {
        return full(b);
    }
    let pieces: Vec<Bytes> = b.chunks(64 * 1024).map(Bytes::copy_from_slice).collect();
    let s = futures::stream::iter(pieces).then(move |p| async move {
        tokio::time::sleep(std::time::Duration::from_millis(drip_ms)).await;
        Ok::<_, std::convert::Infallible>(Frame::data(p))
    });
    BodyExt::boxed(StreamBody::new(s))
}

pub struct Server {
    pub addr: std::net::SocketAddr,
    hits: Arc<AtomicUsize>,
}

impl Server {
    pub fn url(&self, path: &str) -> String {
        format!("http://{}{}", self.addr, path)
    }
    pub fn requests(&self) -> usize {
        self.hits.load(Ordering::SeqCst)
    }
}

pub async fn serve(body: Vec<u8>, b: Behavior) -> Server {
    let mut routes = HashMap::new();
    routes.insert(
        String::from("*"),
        (body, String::from("application/octet-stream")),
    );
    serve_routes(routes, b).await
}

pub async fn serve_routes(routes: HashMap<String, (Vec<u8>, String)>, b: Behavior) -> Server {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let hits = Arc::new(AtomicUsize::new(0));
    let routes = Arc::new(routes);
    let h2 = hits.clone();
    tokio::spawn(async move {
        loop {
            let Ok((stream, _)) = listener.accept().await else {
                break;
            };
            let routes = routes.clone();
            let hits = h2.clone();
            let b = b.clone();
            tokio::spawn(async move {
                let svc = hyper::service::service_fn(move |req: Request<Incoming>| {
                    let routes = routes.clone();
                    let hits = hits.clone();
                    let b = b.clone();
                    async move { Ok::<_, std::convert::Infallible>(handle(req, &routes, &hits, &b).await) }
                });
                let _ = hyper::server::conn::http1::Builder::new()
                    .serve_connection(TokioIo::new(stream), svc)
                    .await;
            });
        }
    });
    Server { addr, hits }
}

async fn handle(
    req: Request<Incoming>,
    routes: &HashMap<String, (Vec<u8>, String)>,
    hits: &AtomicUsize,
    b: &Behavior,
) -> Response<Body> {
    let n = hits.fetch_add(1, Ordering::SeqCst) + 1;
    if b.delay_ms > 0 {
        tokio::time::sleep(std::time::Duration::from_millis(b.delay_ms)).await;
    }
    if let Some(s) = b.status {
        return Response::builder().status(s).body(full(Bytes::new())).unwrap();
    }
    if b.fail_every > 0 && n > 1 && n.is_multiple_of(b.fail_every) {
        return Response::builder().status(500).body(full(Bytes::new())).unwrap();
    }
    let path = req.uri().path().to_string();
    let Some((body, ctype)) = routes.get(&path).or_else(|| routes.get("*")) else {
        return Response::builder().status(404).body(full(Bytes::new())).unwrap();
    };
    let range = req
        .headers()
        .get("range")
        .and_then(|v| v.to_str().ok())
        .map(str::to_string);
    if let (Some(r), false) = (range, b.no_ranges) {
        let spec = r.trim_start_matches("bytes=");
        let (a, z) = spec.split_once('-').unwrap();
        let start: usize = a.parse().unwrap();
        let end: usize = if z.is_empty() {
            body.len() - 1
        } else {
            z.parse::<usize>().unwrap().min(body.len() - 1)
        };
        return Response::builder()
            .status(206)
            .header("content-type", ctype.as_str())
            .header("content-range", format!("bytes {}-{}/{}", start, end, body.len()))
            .header("accept-ranges", "bytes")
            .body(body_of(Bytes::copy_from_slice(&body[start..=end]), b.drip_ms))
            .unwrap();
    }
    Response::builder()
        .status(200)
        .header("content-type", ctype.as_str())
        .body(body_of(Bytes::copy_from_slice(body), b.drip_ms))
        .unwrap()
}
