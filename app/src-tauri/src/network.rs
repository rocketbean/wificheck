//! Notices when this computer moves to another network or its DNS servers change.
use std::net::{IpAddr, Ipv4Addr};

#[derive(Clone, Debug)]
pub struct Network {
    interface: String,
    addresses: Vec<Ipv4Addr>,
    gateway: Vec<Ipv4Addr>,
    gateway_mac: Option<String>,
    dns: Vec<IpAddr>,
}

impl Network {
    pub fn current() -> Option<Network> {
        let interface = netdev::get_default_interface().ok()?;
        let mut addresses: Vec<_> = interface.ipv4.iter().map(|net| net.addr()).collect();
        // IPv6 servers come and go on a network that hasn't changed, so only IPv4 ones count
        let mut dns: Vec<_> = interface.dns_servers.iter().copied().filter(IpAddr::is_ipv4).collect();
        addresses.sort();
        dns.sort();
        if addresses.is_empty() {
            return None;
        }
        let gateway = interface.gateway.as_ref();
        Some(Network {
            interface: interface.name.clone(),
            addresses,
            gateway: gateway.map(|device| device.ipv4.clone()).unwrap_or_default(),
            gateway_mac: gateway
                .map(|device| device.mac_addr.to_string())
                .filter(|mac| mac != "00:00:00:00:00:00"),
            dns,
        })
    }

    /// Two homes can both use 192.168.1.1, so the router's hardware address counts too.
    /// It's sometimes unknown for a moment, and that isn't a change.
    pub fn same_as(&self, other: &Network) -> bool {
        let same_router = match (&self.gateway_mac, &other.gateway_mac) {
            (Some(a), Some(b)) => a == b,
            _ => true,
        };
        same_router
            && self.interface == other.interface
            && self.addresses == other.addresses
            && self.gateway == other.gateway
            && self.dns == other.dns
    }

    /// Keeps the router address we already knew when the new reading lacks it.
    pub fn remember(mut self, earlier: Option<&Network>) -> Network {
        if self.gateway_mac.is_none() {
            self.gateway_mac = earlier.and_then(|network| network.gateway_mac.clone());
        }
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn home() -> Network {
        Network {
            interface: "en0".into(),
            addresses: vec![Ipv4Addr::new(192, 168, 1, 20)],
            gateway: vec![Ipv4Addr::new(192, 168, 1, 1)],
            gateway_mac: Some("02:00:00:00:00:01".into()),
            dns: vec![IpAddr::V4(Ipv4Addr::new(192, 168, 1, 1))],
        }
    }

    #[test]
    fn another_router_with_the_same_addresses_is_a_change() {
        let cafe = Network { gateway_mac: Some("02:00:00:00:00:02".into()), ..home() };
        assert!(!home().same_as(&cafe));
    }

    #[test]
    fn a_new_dns_server_is_a_change() {
        let altered = Network { dns: vec![IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1))], ..home() };
        assert!(!home().same_as(&altered));
    }

    #[test]
    fn a_router_address_that_is_unknown_for_a_moment_is_not_a_change() {
        let unknown = Network { gateway_mac: None, ..home() };
        assert!(home().same_as(&unknown));
        let cafe = Network { gateway_mac: Some("02:00:00:00:00:02".into()), ..home() };
        assert!(!unknown.remember(Some(&home())).same_as(&cafe));
    }
}
