//! Finding devices in the local network. Every device says `_yfme._udp` with a short hash of its id, which
//! tells its own devices who it is and tells others nothing. Only while a pairing page is open does it say
//! its name. Computers do it here; phones ask their system and hand in what they found.
use crate::node::{parse_id, Nearby, Node};
use iroh::EndpointAddr;
use serde::{Deserialize, Serialize};
use std::net::{IpAddr, SocketAddr};

pub const SERVICE: &str = "_yfme._udp";

/// One announcement that was heard.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Heard {
    /// The first 16 hex characters of the BLAKE3 hash of its id.
    pub h: String,
    pub addrs: Vec<IpAddr>,
    pub port: u16,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub kind: Option<String>,
}

pub fn mark(id: &str) -> String {
    let h = blake3::hash(id.as_bytes()).to_hex();
    h[..16].to_string()
}

/// What this device says now: the port, and the words beside it.
pub fn saying(node: &Node) -> (u16, Vec<(String, String)>) {
    let port = node
        .ep()
        .bound_sockets()
        .iter()
        .find(|s| s.is_ipv4())
        .map(|s| s.port())
        .unwrap_or(0);
    let mut words = vec![("h".to_string(), mark(&node.id()))];
    if crate::held(&node.offer).as_ref().is_some_and(|o| o.good()) {
        for (k, v) in [
            ("p", "1".to_string()),
            ("id", node.id()),
            ("name", node.name()),
            ("kind", node.kind().to_string()),
        ] {
            words.push((k.into(), v));
        }
    }
    (port, words)
}

/// Takes in everything that is heard right now.
pub fn heard(node: &Node, all: &[Heard]) {
    let known = node.log.others().unwrap_or_default();
    let mut nearby = vec![];
    for x in all {
        let addrs: Vec<SocketAddr> = x.addrs.iter().map(|a| SocketAddr::new(*a, x.port)).collect();
        if let Some(id) = known.iter().find(|id| mark(id) == x.h) {
            if let Ok(id) = parse_id(id) {
                node.found(
                    addrs
                        .iter()
                        .fold(EndpointAddr::new(id), |a, s| a.with_ip_addr(*s)),
                );
            }
        } else if let Some(id) = x.id.as_ref().filter(|id| mark(id) == x.h && parse_id(id).is_ok()) {
            let name: String = x
                .name
                .clone()
                .unwrap_or_default()
                .chars()
                .filter(|c| !c.is_control())
                .take(60)
                .collect();
            nearby.push(Nearby {
                id: id.clone(),
                name,
                kind: x.kind.clone().unwrap_or_default(),
                addrs,
            });
        }
    }
    nearby.sort_by(|a, b| a.name.cmp(&b.name).then(a.id.cmp(&b.id)));
    nearby.dedup_by(|a, b| a.id == b.id);
    node.set_nearby(nearby);
}

/// The address of a device found nearby.
pub fn addr_of(node: &Node, id: &str) -> Option<EndpointAddr> {
    let n = crate::held(&node.nearby).iter().find(|n| n.id == id).cloned()?;
    let id = parse_id(&n.id).ok()?;
    Some(
        n.addrs
            .iter()
            .fold(EndpointAddr::new(id), |a, s| a.with_ip_addr(*s)),
    )
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub use computers::Near;

#[cfg(not(any(target_os = "android", target_os = "ios")))]
mod computers {
    use super::*;
    use mdns_sd::{ServiceDaemon, ServiceEvent, ServiceInfo};
    use std::collections::HashMap;
    use std::sync::Arc;
    use std::time::Duration;
    use tokio::sync::Notify;

    /// Says who this device is and listens for others, until it is dropped.
    pub struct Near {
        daemon: ServiceDaemon,
        again: Arc<Notify>,
    }

    impl Near {
        pub fn start(node: &Node) -> crate::Result<Near> {
            let daemon = ServiceDaemon::new().map_err(crate::link)?;
            let kind = format!("{SERVICE}.local.");
            let heard_now = daemon.browse(&kind).map_err(crate::link)?;
            let again = Arc::new(Notify::new());
            let (d, n, a) = (daemon.clone(), node.clone(), again.clone());
            // A new name each time: nobody can follow this computer from one network to the next.
            let instance = crate::log::new_id()[..12].to_string();
            let mine = mark(&node.id());
            tokio::spawn(async move {
                let mut last = None;
                loop {
                    let now = saying(&n);
                    if last.as_ref() != Some(&now) {
                        let words: Vec<(&str, &str)> =
                            now.1.iter().map(|(k, v)| (k.as_str(), v.as_str())).collect();
                        let host = format!("yfme-{instance}.local.");
                        match ServiceInfo::new(&kind, &instance, &host, "", now.0, &words[..]) {
                            Ok(i) => {
                                if let Err(e) = d.register(i.enable_addr_auto()) {
                                    log::warn!("near: cannot say who this is: {e}");
                                }
                            }
                            Err(e) => log::warn!("near: {e}"),
                        }
                        last = Some(now);
                    }
                    tokio::select! {
                        _ = a.notified() => {}
                        _ = tokio::time::sleep(Duration::from_secs(5)) => {}
                    }
                }
            });
            let n = node.clone();
            tokio::spawn(async move {
                let mut all: HashMap<String, Heard> = HashMap::new();
                while let Ok(e) = heard_now.recv_async().await {
                    match e {
                        ServiceEvent::ServiceResolved(s) => {
                            let get = |k: &str| s.get_property_val_str(k).map(str::to_string);
                            let h = get("h").unwrap_or_default();
                            if h.is_empty() || h == mine {
                                continue;
                            }
                            let addrs = s.get_addresses().iter().map(|a| a.to_ip_addr()).collect();
                            all.insert(
                                s.get_fullname().to_string(),
                                Heard {
                                    h,
                                    addrs,
                                    port: s.get_port(),
                                    id: get("id"),
                                    name: get("name"),
                                    kind: get("kind"),
                                },
                            );
                        }
                        ServiceEvent::ServiceRemoved(_, name) => {
                            all.remove(&name);
                        }
                        _ => continue,
                    }
                    heard(&n, &all.values().cloned().collect::<Vec<_>>());
                }
            });
            Ok(Near { daemon, again })
        }

        /// The pairing page opened or closed, or the port changed.
        pub fn changed(&self) {
            self.again.notify_one();
        }
    }

    impl Drop for Near {
        fn drop(&mut self) {
            let _ = self.daemon.shutdown();
        }
    }
}
