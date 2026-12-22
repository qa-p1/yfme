//! Adding a device. The link is already encrypted and proves both keys. Pairing proves that the
//! person holds both devices: with the secret in the QR, or with six typed digits through SPAKE2, which
//! gives a guesser one try per connection and nothing to work on afterwards.
use crate::{hex, unhex, CoreError, Result};
use spake2::{Ed25519Group, Identity, Password, Spake2};
use std::time::{Duration, Instant};

pub const LIFE: Duration = Duration::from_secs(300);
pub const TRIES: u32 = 3;

#[derive(Clone)]
pub struct Offer {
    pub secret: [u8; 32],
    pub code: String,
    pub until: Instant,
    pub tries: u32,
}

impl Offer {
    /// How long it still works.
    pub fn left(&self) -> Duration {
        self.until.saturating_duration_since(Instant::now())
    }
    pub fn new() -> Offer {
        Offer {
            secret: rand::random(),
            code: format!("{:06}", rand::random_range(0..1_000_000u32)),
            until: Instant::now() + LIFE,
            tries: TRIES,
        }
    }
    pub fn good(&self) -> bool {
        self.tries > 0 && Instant::now() < self.until
    }
}

impl Default for Offer {
    fn default() -> Self {
        Self::new()
    }
}

/// Bound to both devices and to the side, so it cannot be used anywhere else or sent back.
pub fn proof(key: &[u8; 32], side: &str, joiner: &str, shower: &str) -> String {
    hex(blake3::keyed_hash(key, format!("yfme/1/pair/{side}/{joiner}/{shower}").as_bytes()).as_bytes())
}

pub fn same(a: &str, b: &str) -> bool {
    blake3::hash(a.as_bytes()) == blake3::hash(b.as_bytes()) // compares in constant time
}

pub struct Typed(Spake2<Ed25519Group>);

impl Typed {
    pub fn start(code: &str, joining: bool, joiner: &str, shower: &str) -> (Typed, String) {
        let (pw, a, b) = (
            Password::new(code),
            Identity::new(joiner.as_bytes()),
            Identity::new(shower.as_bytes()),
        );
        let (s, m) = if joining {
            Spake2::start_a(&pw, &a, &b)
        } else {
            Spake2::start_b(&pw, &a, &b)
        };
        (Typed(s), hex(&m))
    }
    pub fn finish(self, theirs: &str) -> Result<[u8; 32]> {
        let m = unhex(theirs).ok_or(CoreError::WrongCode)?;
        let k = self.0.finish(&m).map_err(|_| CoreError::WrongCode)?;
        Ok(*blake3::hash(&k).as_bytes())
    }
}
