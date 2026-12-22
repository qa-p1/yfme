//! Shared HTTP clients.

use reqwest::{Client, RequestBuilder};
use std::sync::OnceLock;
use std::time::Duration;

pub const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36";

/// For pages and small documents (decompresses, follows redirects).
/// Desktop systems also trust their own certificate store (company proxies);
/// phones use the bundled roots.
const NATIVE_ROOTS: bool = cfg!(any(target_os = "windows", target_os = "macos", target_os = "linux"));

pub fn page_client() -> &'static Client {
    static C: OnceLock<Client> = OnceLock::new();
    C.get_or_init(|| {
        Client::builder()
            .user_agent(UA)
            .tls_built_in_native_certs(NATIVE_ROOTS)
            .connect_timeout(Duration::from_secs(15))
            .timeout(Duration::from_secs(30))
            .redirect(reqwest::redirect::Policy::limited(10))
            .build()
            .expect("http client")
    })
}

/// For media bytes: no transparent decompression, so byte ranges stay exact.
pub fn dl_client() -> &'static Client {
    static C: OnceLock<Client> = OnceLock::new();
    C.get_or_init(|| {
        Client::builder()
            .user_agent(UA)
            .tls_built_in_native_certs(NATIVE_ROOTS)
            .no_gzip()
            .no_brotli()
            .connect_timeout(Duration::from_secs(15))
            .read_timeout(Duration::from_secs(40))
            .redirect(reqwest::redirect::Policy::limited(10))
            .pool_max_idle_per_host(16)
            .build()
            .expect("http client")
    })
}

pub fn with_headers(mut rb: RequestBuilder, headers: &[(String, String)]) -> RequestBuilder {
    for (k, v) in headers {
        // Encoding is ours to decide; a copied Accept-Encoding would break byte ranges.
        if k.eq_ignore_ascii_case("accept-encoding") || k.eq_ignore_ascii_case("range") {
            continue;
        }
        rb = rb.header(k.as_str(), v.as_str());
    }
    rb
}

#[derive(Debug, thiserror::Error)]
pub enum NetError {
    #[error("link expired (HTTP {0})")]
    Expired(u16),
    #[error("server said HTTP {0}")]
    Status(u16),
    #[error("stopped")]
    Stopped,
}

pub fn status_error(code: u16) -> NetError {
    match code {
        401 | 403 | 410 => NetError::Expired(code),
        c => NetError::Status(c),
    }
}
