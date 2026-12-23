//! Shared HTTP clients.

use reqwest::{Client, RequestBuilder, Response};
use std::sync::OnceLock;
use std::time::Duration;
use tokio_util::sync::CancellationToken;

pub const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36";

/// With `YFME_OFFLINE=1` nothing is asked from the network. Only this computer itself, for tests.
pub fn allowed(url: &str) -> bool {
    if std::env::var("YFME_OFFLINE").is_ok_and(|v| v == "1") {
        return url::Url::parse(url)
            .ok()
            .and_then(|u| u.host_str().map(|h| h == "127.0.0.1" || h == "localhost"))
            .unwrap_or(false);
    }
    true
}

/// For pages and small documents (decompresses, follows redirects).
/// Desktop systems also trust their own certificate store (company proxies);
/// phones use the bundled roots.
const NATIVE_ROOTS: bool = cfg!(any(
    target_os = "windows",
    target_os = "macos",
    target_os = "linux"
));

/// This device, the home network, and other addresses that no site on the internet has.
fn at_home(u: &url::Url) -> bool {
    use std::net::IpAddr::{V4, V6};
    let ip = match u.host() {
        Some(url::Host::Ipv4(a)) => V4(a),
        Some(url::Host::Ipv6(a)) => a.to_ipv4_mapped().map_or(V6(a), V4),
        Some(url::Host::Domain(d)) => return d.eq_ignore_ascii_case("localhost"),
        None => return true,
    };
    match ip {
        V4(a) => {
            a.is_private()
                || a.is_loopback()
                || a.is_link_local()
                || a.octets()[0] == 0
                || a.octets()[0] == 100 && (64..128).contains(&a.octets()[1])
        }
        V6(a) => a.is_loopback() || a.is_unspecified() || a.is_unique_local() || a.is_unicast_link_local(),
    }
}

/// Whether one address may send yfme on to the next. A site on the internet may not send it into the home network.
fn may_go(from: &url::Url, to: &url::Url) -> bool {
    at_home(from) || !at_home(to)
}

fn hops() -> reqwest::redirect::Policy {
    reqwest::redirect::Policy::custom(|a| {
        if a.previous().len() > 10 {
            a.error("too many")
        } else if a.previous().last().is_none_or(|from| may_go(from, a.url())) {
            a.follow()
        } else {
            a.error("into the home network")
        }
    })
}

pub fn page_client() -> &'static Client {
    static C: OnceLock<Client> = OnceLock::new();
    C.get_or_init(|| {
        Client::builder()
            .user_agent(UA)
            .tls_built_in_native_certs(NATIVE_ROOTS)
            .connect_timeout(Duration::from_secs(15))
            .timeout(Duration::from_secs(30))
            .redirect(hops())
            .build()
            .unwrap_or_default()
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
            .redirect(hops())
            .pool_max_idle_per_host(16)
            .build()
            .unwrap_or_default()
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

/// Asks, and stops waiting for the answer at once when it is not wanted any more.
pub async fn send(ask: RequestBuilder, stop: &CancellationToken) -> anyhow::Result<Response> {
    tokio::select! {
        _ = stop.cancelled() => Err(NetError::Stopped.into()),
        r = ask.send() => Ok(r?),
    }
}

#[derive(Debug, thiserror::Error)]
pub enum NetError {
    #[error("link expired (HTTP {0})")]
    Expired(u16),
    #[error("server said HTTP {0}")]
    Status(u16),
    #[error("the file at the site is another one now")]
    Changed,
    #[error("stopped")]
    Stopped,
}

pub fn status_error(code: u16) -> NetError {
    match code {
        401 | 403 | 410 => NetError::Expired(code),
        c => NetError::Status(c),
    }
}

#[cfg(test)]
mod tests {
    use super::may_go;

    #[test]
    fn a_site_cannot_send_us_to_the_router() {
        let u = |s: &str| url::Url::parse(s).expect("an address");
        let site = u("https://cdn.example.org/v.mp4");
        for to in [
            "http://192.168.1.1/reboot",
            "http://127.0.0.1:631/",
            "http://[::1]/",
            "http://[::ffff:10.0.0.1]/",
            "http://localhost/",
        ] {
            assert!(!may_go(&site, &u(to)), "{to}");
        }
        assert!(may_go(&site, &u("https://1.1.1.1/v.mp4")));
        assert!(may_go(
            &u("http://192.168.1.5/film"),
            &u("http://192.168.1.5/film.mp4")
        ));
    }
}
