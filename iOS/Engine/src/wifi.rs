use crate::{device, hash, invalid, item, local_address, Result, Transport};
use serde_json::{json, Value};
use std::{collections::BTreeSet, net::Ipv4Addr, time::Duration};
use tokio::time::sleep;

pub fn validate(ssid: &str, password: &str) -> Result<()> {
    if ssid.is_empty() || ssid.len() > 32 || ssid.contains('\0') {
        return Err(invalid("Wi-Fi names must be 1 to 32 bytes long."));
    }
    if password.len() > 64 || password.contains('\0') {
        return Err(invalid("Check the Wi-Fi password length."));
    }
    Ok(())
}

fn networks(menu: &Value) -> Result<Value> {
    let aps = item(menu, "wireless_access_points")?["VALUE"]
        .as_array()
        .ok_or_else(|| device("The soundbar didn’t return a Wi-Fi list."))?;
    let names: BTreeSet<_> = aps
        .iter()
        .filter_map(|ap| ap["NAME"].as_str())
        .filter(|name| validate(name, "").is_ok())
        .collect();
    Ok(json!({"networks":names}))
}

fn joined(menu: &Value, ssid: &str, old_ip: Ipv4Addr) -> Option<Ipv4Addr> {
    let text = |key: &str| item(menu, key).ok()?["VALUE"].as_str();
    if text("connection_status")? != "Connected" || text("current_ssid_name")? != ssid {
        return None;
    }
    local_address(text("ip_address")?).filter(|ip| *ip != old_ip)
}

impl Transport {
    async fn begin_scan(&self, auth: &str) -> Result<()> {
        self.action("network", "start_ap_search", auth).await?;
        sleep(Duration::from_secs(6)).await;
        Ok(())
    }

    pub async fn scan(&self, auth: &str) -> Result<Value> {
        self.begin_scan(auth).await?;
        let menu = self.menu("network", auth).await;
        let _ = self.action("network", "stop_ap_search", auth).await;
        networks(&menu?)
    }

    async fn network_hash(&self, key: &str, auth: &str) -> Result<i64> {
        let menu = self.menu("network", auth).await?;
        hash(item(&menu, key)?)
    }

    pub async fn join(
        &self,
        ssid: &str,
        password: &str,
        auth: &str,
        old_ip: Ipv4Addr,
    ) -> Result<Value> {
        let pending = || json!({"pending":true});
        self.begin_scan(auth).await?;
        let mut sent_password = false;
        let result = async {
            let ap = "current_access_point";
            let version = self.network_hash(ap, auth).await?;
            self.modify("network", ap, version, &json!([{"NAME":ssid}]), auth)
                .await?;
            let pw = "set_wifi_password";
            let version = self.network_hash(pw, auth).await?;
            sent_password = true;
            self.modify("network", pw, version, &json!(password), auth)
                .await
        }
        .await;
        // The old setup address may disappear immediately after setting the
        // password. Loss of contact means "pending", never "connected".
        if matches!(&result, Err(e) if sent_password && e.code == "offline") {
            return Ok(pending());
        }
        let stop = self.action("network", "stop_ap_search", auth).await;
        result?;
        if let Err(error) = stop {
            if error.code == "offline" {
                return Ok(pending());
            }
            return Err(error);
        }
        for _ in 0..6 {
            sleep(Duration::from_secs(3)).await;
            let menu = match self.menu("network", auth).await {
                Ok(menu) => menu,
                Err(e) if e.code == "offline" => break,
                Err(e) => return Err(e),
            };
            if let Some(ip) = joined(&menu, ssid, old_ip) {
                return Ok(json!({"pending":false,"address":ip.to_string()}));
            }
        }
        Ok(pending())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sorted_distinct_networks() {
        let menu = json!({"ITEMS":[{"CNAME":"wireless_access_points","VALUE":[
            {"NAME":"Z"},{"NAME":""},{"NAME":"A"},{"NAME":"Z"},{"NAME":"  A"}
        ]}]});
        assert_eq!(
            networks(&menu).unwrap(),
            json!({"networks":["  A","A","Z"]})
        );
        assert!(validate(&"é".repeat(17), "").is_err());
        assert!(validate("Guest", "").is_ok());
    }

    #[test]
    fn rejects_stale_network_details() {
        let mut menu = json!({"ITEMS":[
            {"CNAME":"connection_status","VALUE":"Connected"},
            {"CNAME":"current_ssid_name","VALUE":"Guest"},
            {"CNAME":"ip_address","VALUE":"10.1.1.3"}
        ]});
        let ip = Ipv4Addr::new(10, 1, 1, 3);
        let old = Ipv4Addr::new(192, 168, 0, 1);
        assert_eq!(joined(&menu, "Guest", old), Some(ip));
        assert_eq!(joined(&menu, "Home", old), None);
        assert_eq!(joined(&menu, "Guest", ip), None);
        menu["ITEMS"][0]["VALUE"] = json!("Disconnected");
        assert_eq!(joined(&menu, "Guest", old), None);
    }
}
