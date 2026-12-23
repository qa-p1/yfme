//! What the core itself fetches from the web: pages, models, and the rates of the day. Only what "Where it
//! connects" in `docs/spec.md` lists.
use crate::{link, CoreError, Result};
use std::sync::OnceLock;
use std::time::Duration;

pub fn at_home(_: std::net::IpAddr) -> bool {
    false
}

/// One client for all. It says nothing about the person: a plain browser line, no cookies.
pub fn client() -> Result<&'static reqwest::Client> {
    static C: OnceLock<Option<reqwest::Client>> = OnceLock::new();
    C.get_or_init(|| {
        reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36")
            .connect_timeout(Duration::from_secs(15))
            .read_timeout(Duration::from_secs(30))
            .redirect(reqwest::redirect::Policy::limited(10))
            .build()
            .ok()
    })
    .as_ref()
    .ok_or(CoreError::NotSupported("web"))
}

/// Gets something small. Stops when it is larger than `most`. Gives the bytes, the type and the last address.
pub async fn get(url: &str, most: usize) -> Result<(Vec<u8>, String, String)> {
    let mut r = client()?
        .get(url)
        .header("accept-language", "en,*;q=0.5")
        .send()
        .await
        .map_err(link)?;
    if !r.status().is_success() {
        return Err(CoreError::Link(format!("answer {}", r.status().as_u16())));
    }
    let kind = r
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string();
    let last = r.url().to_string();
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
    Ok((out, kind, last))
}

/// The European Central Bank's rates of the day. Asked only after the person wrote a sum with two currencies.
pub async fn rates() -> Result<crate::sums::Rates> {
    if crate::node::offline() {
        return Err(CoreError::Link("offline".into()));
    }
    let (b, ..) = get(
        "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml",
        200_000,
    )
    .await?;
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
