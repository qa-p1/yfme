//! What a place and a Wi-Fi say to somebody who has no yfme: when they are copied, and when they are shared.
use crate::thing::Thing;

/// None for every other kind: those say what is written in them.
pub fn words(t: &Thing) -> Option<String> {
    match t.kind.as_str() {
        "place" => Some(place(t)).filter(|s| !s.is_empty()),
        "code" => wifi(t.text("text")),
        _ => None,
    }
}

/// Its name, what is written about it, and a link that every phone and computer opens in a map.
fn place(t: &Thing) -> String {
    let at = t.f.get("place");
    let number = |k: &str| at.and_then(|p| p[k].as_f64()).unwrap_or(0.0);
    let (lat, lon) = (number("lat"), number("lon"));
    let mut name = t.text("title").trim();
    if name.is_empty() {
        name = at.and_then(|p| p["name"].as_str()).unwrap_or("").trim();
    }
    let link = if lat != 0.0 || lon != 0.0 {
        format!("https://www.google.com/maps/search/?api=1&query={lat},{lon}")
    } else {
        String::new()
    };
    [name, t.text("text").trim(), &link]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join("\n")
}

/// Name and password of `WIFI:T:WPA;S:name;P:password;;`, where a backslash keeps the next letter as it is.
pub(crate) fn wifi_of(text: &str) -> Option<(String, String)> {
    let rest = text.trim().strip_prefix("WIFI:")?;
    let (mut name, mut password) = (String::new(), String::new());
    let (mut key, mut now) = (String::new(), String::new());
    let mut letters = rest.chars();
    while let Some(c) = letters.next() {
        match c {
            '\\' => now.extend(letters.next()),
            ':' if key.is_empty() => key = std::mem::take(&mut now),
            ';' => {
                let value = std::mem::take(&mut now);
                match std::mem::take(&mut key).as_str() {
                    "S" => name = value,
                    "P" => password = value,
                    _ => {}
                }
            }
            _ => now.push(c),
        }
    }
    (!name.is_empty()).then_some((name, password))
}

fn wifi(text: &str) -> Option<String> {
    let (name, password) = wifi_of(text)?;
    Some(if password.is_empty() {
        format!("Wi-Fi: {name}")
    } else {
        format!("Wi-Fi: {name}\nPassword: {password}")
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn thing(kind: &str, f: serde_json::Value) -> Thing {
        Thing {
            kind: kind.into(),
            f: serde_json::from_value(f).unwrap(),
            ..Default::default()
        }
    }

    #[test]
    fn a_place_says_its_name_and_a_link() {
        let at = json!({ "lat": 54.9743, "lon": -1.6087, "metres": 20, "name": "Old" });
        let t = thing(
            "place",
            json!({ "title": "Parked", "text": "Level 2", "place": at }),
        );
        assert_eq!(
            words(&t).unwrap(),
            "Parked\nLevel 2\nhttps://www.google.com/maps/search/?api=1&query=54.9743,-1.6087"
        );
        let t = thing("place", json!({ "place": at }));
        assert!(words(&t).unwrap().starts_with("Old\nhttps://"));
        // Without a pin only the words are known.
        let t = thing("place", json!({ "title": "Aunt May" }));
        assert_eq!(words(&t).unwrap(), "Aunt May");
        assert_eq!(words(&thing("place", json!({}))), None);
    }

    #[test]
    fn a_wifi_says_its_name_and_password() {
        let t = thing("code", json!({ "text": r"WIFI:T:WPA;S:Caf\;e;P:a\:b\\c;;" }));
        assert_eq!(words(&t).unwrap(), "Wi-Fi: Caf;e\nPassword: a:b\\c");
        let t = thing("code", json!({ "text": "WIFI:T:nopass;S:Open;;" }));
        assert_eq!(words(&t).unwrap(), "Wi-Fi: Open");
        assert_eq!(words(&thing("code", json!({ "text": "let x = 1;" }))), None);
        assert_eq!(words(&thing("text", json!({ "text": "WIFI:S:x;;" }))), None);
    }
}
