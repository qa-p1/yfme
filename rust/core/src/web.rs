//! What the core itself fetches from the web: pages, models, and the rates of the day. Only what "Where it
//! connects" in `docs/spec.md` lists.
use crate::{link, CoreError, Result};
use std::net::{IpAddr, SocketAddr};
use std::sync::OnceLock;
use std::time::Duration;

/// Addresses of this device, of the home network, and others that no site on the internet has.
pub fn at_home(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(a) => {
            let o = a.octets();
            a.is_private()
                || a.is_loopback()
                || a.is_link_local()
                || a.is_unspecified()
                || a.is_broadcast()
                || a.is_multicast()
                || o[0] == 0
                || o[0] == 100 && (64..128).contains(&o[1])
        }
        IpAddr::V6(a) => {
            let s = a.segments();
            if let Some(v4) = a.to_ipv4_mapped() {
                return at_home(v4.into());
            }
            let low = std::net::Ipv4Addr::from(((s[6] as u32) << 16) | s[7] as u32);
            a.is_loopback()
                || a.is_unspecified()
                || a.is_multicast()
                || a.is_unique_local()
                || a.is_unicast_link_local()
                || (s[..6] == [0x64, 0xff9b, 0, 0, 0, 0] && at_home(low.into()))
                || (s[..6] == [0; 6] && at_home(low.into()))
        }
    }
}

fn literal(u: &reqwest::Url) -> Option<IpAddr> {
    u.host_str()?.trim_matches(['[', ']']).parse().ok()
}

/// How far a dropped link reaches. The person may keep a page of their own router; a page may not make yfme ask it for
/// anything, neither with a picture nor by sending it on.
#[derive(Clone, Debug, PartialEq)]
pub struct Reach {
    /// The link's own host and port, when those are in the home network.
    home: Option<(String, u16)>,
}

impl Reach {
    pub async fn of(link: &reqwest::Url) -> Reach {
        let host = link.host_str().unwrap_or("").to_string();
        let port = link.port_or_known_default().unwrap_or(0);
        let home = match literal(link) {
            Some(ip) => at_home(ip),
            None => tokio::net::lookup_host((host.as_str(), port))
                .await
                .is_ok_and(|mut l| l.any(|a| at_home(a.ip()))),
        };
        Reach {
            home: home.then_some((host, port)),
        }
    }

    fn may(&self, u: &reqwest::Url) -> bool {
        if !matches!(u.scheme(), "http" | "https") {
            return false;
        }
        let host = u.host_str().unwrap_or("");
        if crate::node::offline() && !matches!(host, "127.0.0.1" | "localhost") {
            return false;
        }
        match &self.home {
            Some((h, p)) if h == host => u.port_or_known_default() == Some(*p),
            _ => !literal(u).is_some_and(at_home),
        }
    }

    pub fn client(&self) -> Result<reqwest::Client> {
        let (me, names) = (self.clone(), self.clone());
        web()
            .redirect(reqwest::redirect::Policy::custom(move |a| {
                if a.previous().len() > 10 {
                    a.error("too many")
                } else if me.may(a.url()) {
                    a.follow()
                } else {
                    a.error("not there")
                }
            }))
            .dns_resolver(std::sync::Arc::new(names))
            .build()
            .map_err(link)
    }

    /// Asks for one address, when it may be asked.
    pub async fn ask(&self, c: &reqwest::Client, url: &str, accept: &str) -> Result<reqwest::Response> {
        let u = reqwest::Url::parse(url).map_err(|_| CoreError::Refused("address"))?;
        if !self.may(&u) {
            return Err(CoreError::Refused("address"));
        }
        let r = c
            .get(u)
            .header("accept", accept)
            .header("accept-language", "en,*;q=0.5")
            .send()
            .await
            .map_err(link)?;
        if !r.status().is_success() {
            return Err(CoreError::Link(format!("answer {}", r.status().as_u16())));
        }
        Ok(r)
    }
}

/// A name can lead into the home network as well as a number.
impl reqwest::dns::Resolve for Reach {
    fn resolve(&self, name: reqwest::dns::Name) -> reqwest::dns::Resolving {
        let me = self.clone();
        Box::pin(async move {
            let own = me.home.as_ref().is_some_and(|h| h.0 == name.as_str());
            let all: Vec<SocketAddr> = tokio::net::lookup_host((name.as_str(), 0))
                .await?
                .filter(|a| own || !at_home(a.ip()))
                .collect();
            if all.is_empty() {
                return Err("no such address".into());
            }
            Ok::<_, Box<dyn std::error::Error + Send + Sync>>(Box::new(all.into_iter()) as reqwest::dns::Addrs)
        })
    }
}

fn web() -> reqwest::ClientBuilder {
    reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36")
        .connect_timeout(Duration::from_secs(15))
        .read_timeout(Duration::from_secs(30))
}

/// One client for models and rates, whose addresses stand in yfme itself. It says nothing about the person: a plain browser line, no cookies.
pub fn client() -> Result<&'static reqwest::Client> {
    static C: OnceLock<Option<reqwest::Client>> = OnceLock::new();
    C.get_or_init(|| {
        web()
            .redirect(reqwest::redirect::Policy::limited(10))
            .build()
            .ok()
    })
    .as_ref()
    .ok_or(CoreError::NotSupported("web"))
}

/// Reads an answer, and stops when it is larger than `most`.
pub async fn read(mut r: reqwest::Response, most: usize) -> Result<Vec<u8>> {
    if r.content_length().is_some_and(|n| n > most as u64) {
        return Err(CoreError::Refused("too large"));
    }
    let mut out = vec![];
    while let Some(b) = r.chunk().await.map_err(link)? {
        out.extend_from_slice(&b);
        if out.len() > most {
            return Err(CoreError::Refused("too large"));
        }
    }
    Ok(out)
}

/// The European Central Bank's rates of the day. Asked only after the person wrote a sum with two currencies.
pub async fn rates() -> Result<crate::sums::Rates> {
    if crate::node::offline() {
        return Err(CoreError::Link("offline".into()));
    }
    let r = client()?
        .get("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")
        .send()
        .await
        .map_err(link)?;
    if !r.status().is_success() {
        return Err(CoreError::Link(format!("answer {}", r.status().as_u16())));
    }
    let b = read(r, 200_000).await?;
    read_rates(&String::from_utf8_lossy(&b)).ok_or(CoreError::Damaged)
}

pub fn read_rates(xml: &str) -> Option<crate::sums::Rates> {
    let value = |s: &str, k: &str| -> Option<String> {
        let from = s.find(&format!("{k}="))? + k.len() + 1;
        let q = s[from..].chars().next()?;
        let rest = &s[from + 1..];
        Some(rest[..rest.find(q)?].to_string())
    };
    let mut out = crate::sums::Rates::default();
    for tag in xml.split('<').filter(|t| t.starts_with("Cube")) {
        if let Some(d) = value(tag, "time") {
            out.date = d;
        }
        if let (Some(c), Some(r)) = (
            value(tag, "currency"),
            value(tag, "rate").and_then(|r| r.parse::<f64>().ok()),
        ) {
            out.per_euro.insert(c, r);
        }
    }
    (!out.date.is_empty() && out.per_euro.len() > 5).then_some(out)
}

#[cfg(test)]
mod tests {
    #[test]
    fn rates_of_the_day() {
        let x = "<gesmes:Envelope><Cube><Cube time='2026-03-12'><Cube currency='USD' rate='1.0850'/><Cube currency=\"JPY\" rate=\"161.2\"/><Cube currency='GBP' rate='0.84'/><Cube currency='INR' rate='90.1'/><Cube currency='CHF' rate='0.95'/><Cube currency='SEK' rate='11.2'/></Cube></Cube></gesmes:Envelope>";
        let r = super::read_rates(x).unwrap();
        assert_eq!(
            (r.date.as_str(), r.per_euro["USD"], r.per_euro["JPY"]),
            ("2026-03-12", 1.085, 161.2)
        );
        assert!(super::read_rates("<html>sorry</html>").is_none());
    }
}
