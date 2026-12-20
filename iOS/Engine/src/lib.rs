//! Swift passes one UTF-8 JSON request and receives one UTF-8 JSON reply.
//! No executable helper, listening socket, logging, or filesystem access.
mod bridge;
mod controls;
#[cfg(test)]
mod simulations;
mod transport;
mod wifi;

use serde::Deserialize;
use serde_json::{json, Map, Value};
use std::net::Ipv4Addr;
use transport::Transport;

const MENU_ROOT: &str = "/menu_native/dynamic/audio_settings";
type Result<T> = std::result::Result<T, Error>;

#[derive(Debug)]
struct Error {
    code: &'static str,
    message: String,
    partial: bool,
}

impl Error {
    fn new(code: &'static str, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
            partial: false,
        }
    }
    fn auth() -> Self {
        Self::new("auth", "Pair with the soundbar to continue.")
    }
    fn failed_write(mut self) -> Self {
        self.partial = true;
        self.message
            .push_str(" Refresh to check which changes took effect.");
        self
    }
    fn reply(self) -> Value {
        json!({"ok":false,"error":self.message,"code":self.code,"partial":self.partial})
    }
}

fn device(msg: impl Into<String>) -> Error {
    Error::new("device", msg)
}
fn invalid(msg: impl Into<String>) -> Error {
    Error::new("invalid", msg)
}

fn local_address(ip: &str) -> Option<Ipv4Addr> {
    ip.parse::<Ipv4Addr>()
        .ok()
        .filter(|ip| ip.is_private() || ip.is_link_local())
}

#[derive(Deserialize)]
struct Command {
    ip: String,
    auth: Option<String>,
    identifier: Option<String>,
    #[serde(rename = "clientID")]
    client_id: Option<String>,
    #[serde(flatten)]
    operation: Operation,
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
enum Operation {
    Probe,
    Read,
    Write {
        values: Map<String, Value>,
        #[serde(rename = "volumeFrom")]
        volume_from: Option<i64>,
    },
    Bluetooth,
    PairStart,
    PairConfirm {
        token: i64,
        challenge: i64,
    },
    Scan,
    Join {
        ssid: String,
        password: String,
    },
}

// A phone has its own stable local identity. Reusing the desktop ID could
// invalidate the Mac's pairing when the phone connects to the same bar.
fn pairing_id(id: Option<&str>) -> Result<&str> {
    id.filter(|id| {
        id.strip_prefix("vizi-").is_some_and(|suffix| {
            suffix.len() == 16 && suffix.bytes().all(|b| b.is_ascii_hexdigit())
        })
    })
    .ok_or_else(|| invalid("Missing or invalid pairing identity."))
}

fn item<'a>(menu: &'a Value, key: &str) -> Result<&'a Value> {
    menu["ITEMS"]
        .as_array()
        .and_then(|items| items.iter().find(|v| v["CNAME"] == key))
        .ok_or_else(|| device("The soundbar didn’t return a required setting."))
}

fn hash(item: &Value) -> Result<i64> {
    item["HASHVAL"]
        .as_i64()
        .ok_or_else(|| device("Missing setting version. Refresh and try again."))
}

fn token(auth: Option<&str>) -> Result<&str> {
    auth.filter(|s| !s.is_empty() && s.len() <= 1024 && s.bytes().all(|b| b.is_ascii_graphic()))
        .ok_or_else(Error::auth)
}

impl Transport {
    async fn identify(&self, expected: Option<&str>) -> Result<Value> {
        let info = self.get("/state/device/deviceinfo", None).await?;
        let data = &item(&info, "deviceinfo")?["VALUE"];
        let name = data["NAME"].as_str().unwrap_or_default();
        if name != "SB3851-D0"
            || data["SETTINGS_ROOT"] != "audio_settings"
            || data["CAPABILITIES"]["type"] != "sb"
        {
            return Err(device("This address doesn’t belong to a Vizio SB3851-D0."));
        }
        // Handle an unavailable serial in setup mode before pairing.
        // A cert-only pin created then must survive a subsequent Wi-Fi
        // change. An existing cert + serial binding can never downgrade.
        let identifier = if expected.is_some_and(|id| id.starts_with("tls-")) {
            self.identifier(None)?
        } else {
            let response = self
                .get(
                    &format!("{MENU_ROOT}/system/system_information/speaker_information"),
                    None,
                )
                .await;
            let speaker = match response {
                Ok(speaker) => speaker,
                Err(e) if e.code == "auth" => Value::Null,
                Err(e) => return Err(e),
            };
            let serial = item(&speaker, "serial_number")
                .ok()
                .and_then(|i| i["VALUE"].as_str())
                .filter(|s| !s.trim().is_empty());
            self.identifier(serial)?
        };
        if expected.is_some_and(|id| id != identifier) {
            return Err(Error::new(
                "identity",
                "A different device answered. Check the soundbar address.",
            ));
        }
        Ok(json!({"name":name, "model":name, "identifier":identifier}))
    }

    async fn menu(&self, section: &str, auth: &str) -> Result<Value> {
        self.get(&format!("{MENU_ROOT}/{section}"), Some(auth))
            .await
    }

    async fn modify(
        &self,
        section: &str,
        key: &str,
        version: i64,
        value: &Value,
        auth: &str,
    ) -> Result<()> {
        let body = json!({"REQUEST":"MODIFY", "HASHVAL":version, "VALUE":value});
        self.put(&format!("{MENU_ROOT}/{section}/{key}"), body, Some(auth))
            .await?;
        Ok(())
    }

    async fn action(&self, section: &str, key: &str, auth: &str) -> Result<()> {
        let menu = self.menu(section, auth).await?;
        let action = item(&menu, key)?;
        if action["TYPE"] != "T_ACTION_V1" {
            return Err(device("The soundbar doesn’t support this action."));
        }
        let body = json!({"REQUEST":"ACTION", "HASHVAL":hash(action)?, "VALUE":"T_ACTION_V1"});
        self.put(&format!("{MENU_ROOT}/{section}/{key}"), body, Some(auth))
            .await?;
        Ok(())
    }

    async fn start(&self, client_id: &str) -> Result<Value> {
        let request = json!({"DEVICE_NAME":"vizi.OG iPhone", "DEVICE_ID":client_id});
        let data = self.put("/pairing/start", request, None).await?;
        let token = data["ITEM"]["PAIRING_REQ_TOKEN"]
            .as_i64()
            .ok_or_else(|| device("Pairing didn’t start. Try again."))?;
        if data["ITEM"]["CHALLENGE_TYPE"] != 6 {
            return Err(device(
                "The soundbar requested an unfamiliar pairing method.",
            ));
        }
        Ok(json!({"token":token, "challenge":6}))
    }

    async fn confirm(&self, request_token: i64, challenge: i64, client_id: &str) -> Result<Value> {
        let request = json!({
            "DEVICE_ID": client_id, "CHALLENGE_TYPE": challenge,
            "RESPONSE_VALUE": "0000", "PAIRING_REQ_TOKEN": request_token
        });
        let data = self.put("/pairing/pair", request, None).await?;
        let auth = token(data["ITEM"]["AUTH_TOKEN"].as_str())?;
        Ok(json!({"auth":auth}))
    }
}

async fn run(cmd: Command) -> Result<Value> {
    use Operation::*;
    let ip = local_address(&cmd.ip)
        .ok_or_else(|| invalid("Enter the soundbar’s local IPv4 address."))?;
    let auth = match &cmd.operation {
        Probe | PairStart => "",
        PairConfirm { challenge: 6, .. } => "",
        PairConfirm { .. } => return Err(invalid("Pair with the soundbar’s Volume Up button.")),
        _ => token(cmd.auth.as_deref())?,
    };
    // Discovery is the only operation allowed without a saved or freshly
    // probed identity. Check this before sending pairing or auth material.
    if !matches!(&cmd.operation, Probe) && cmd.identifier.as_deref().is_none_or(str::is_empty) {
        return Err(invalid("Verify the soundbar before connecting."));
    }
    let client_id = match &cmd.operation {
        PairStart | PairConfirm { .. } => pairing_id(cmd.client_id.as_deref())?,
        _ => "",
    };
    match &cmd.operation {
        Write { values, .. } => controls::validate(values)?,
        Join { ssid, password } => wifi::validate(ssid, password)?,
        _ => (),
    }

    let client = Transport::new(ip)?;
    let identity = client.identify(cmd.identifier.as_deref()).await?;
    let mut reply = match cmd.operation {
        Probe => json!({}),
        Read => client.read(auth).await?,
        Write {
            values,
            volume_from,
        } => client.write(values, auth, volume_from).await?,
        Bluetooth => {
            client.action("audio", "bluetooth_pair", auth).await?;
            json!({})
        }
        PairStart => client.start(client_id).await?,
        PairConfirm { token, challenge } => client.confirm(token, challenge, client_id).await?,
        Scan => client.scan(auth).await?,
        Join { ssid, password } => client.join(&ssid, &password, auth, ip).await?,
    };
    for key in ["name", "model", "identifier"] {
        reply[key] = identity[key].clone();
    }
    reply["ok"] = Value::Bool(true);
    Ok(reply)
}

const MAX_REQUEST: usize = 16_384;

fn command(bytes: &[u8]) -> Result<Command> {
    if bytes.len() > MAX_REQUEST {
        return Err(invalid("Command too large."));
    }
    serde_json::from_slice(bytes).map_err(|_| invalid("Invalid soundbar command."))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_only_lan_addresses() {
        for ip in [
            "127.0.0.1",
            "localhost",
            "8.8.8.8",
            "169.255.0.1",
            "172.32.0.3",
            "192.168.0.5:7777",
            "10.0.0.1@example.com",
            "::1",
        ] {
            assert!(local_address(ip).is_none());
        }
        for ip in ["169.254.1.9", "172.16.0.3", "10.0.0.1", "192.168.0.1"] {
            assert!(local_address(ip).is_some());
        }
    }

    #[test]
    fn parses_optional_volume_baseline() {
        let data = br#"{"op":"write","ip":"10.0.0.1","values":{"volume":19},"volumeFrom":16}"#;
        let cmd = command(data.as_slice()).unwrap();
        assert!(matches!(
            cmd.operation,
            Operation::Write {
                volume_from: Some(16),
                ..
            }
        ));
        let data = br#"{"op":"write","ip":"10.0.0.1","values":{"volume":19}}"#;
        let cmd = command(data.as_slice()).unwrap();
        assert!(matches!(
            cmd.operation,
            Operation::Write {
                volume_from: None,
                ..
            }
        ));
        let data = br#"{"op":"write","ip":"10.0.0.1","values":{"volume":19},"volumeFrom":"16"}"#;
        assert!(command(data.as_slice()).is_err());
    }

    #[test]
    fn parses_ipc() {
        let cmd =
            command(br#"{"op":"pairConfirm","ip":"10.0.0.1","token":11,"challenge":6}"#.as_slice())
                .unwrap();
        assert!(matches!(
            cmd.operation,
            Operation::PairConfirm {
                token: 11,
                challenge: 6
            }
        ));
        assert!(command(br#"{"op":"write","ip":"10.0.0.1"}"#.as_slice()).is_err());
        assert!(command([b' '; 20000].as_slice()).is_err());
        assert!(token(Some("ABC\r\n")).is_err());
    }
}
