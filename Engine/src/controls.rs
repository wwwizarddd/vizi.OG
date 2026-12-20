use crate::{device, hash, invalid, item, Result, Transport};
use serde_json::{json, Map, Value};
use std::time::Duration;

// Changing an input or EQ can reset individual settings. Set these first
// and always fetch the current version after the preceding change.
const ORDER: &[&str] = &[
    "current_input",
    "eq",
    "surround_sound",
    "truvolume",
    "night_mode",
    "bass",
    "treble",
    "center",
    "subwoofer",
    "surround_volume",
    "surround_balance",
    "av_delay",
    "volume",
    "mute",
];
const INPUTS: &[&str] = &[
    "AUX",
    "Digital",
    "Optical",
    "HDMI",
    "HDMI-ARC",
    "Bluetooth",
    "USB",
    "CAST",
];

fn valid(key: &str, value: &Value) -> bool {
    // Per-item static SmartCast metadata for SB3851-D0. The device reports
    // master levels above its advertised 12, so retain the old app's scale.
    match key {
        "eq" => matches!(value.as_str(), Some("Movie" | "Music")),
        "surround_sound" | "truvolume" | "night_mode" | "mute" => {
            matches!(value.as_str(), Some("On" | "Off"))
        }
        "current_input" => value.as_str().is_some_and(|x| INPUTS.contains(&x)),
        "volume" => matches!(value.as_i64(), Some(0..=100)),
        "av_delay" => matches!(value.as_i64(), Some(0..=8)),
        "bass" | "treble" | "center" | "surround_volume" | "surround_balance" | "subwoofer" => {
            matches!(value.as_i64(), Some(-12..=12))
        }
        _ => false,
    }
}

pub fn validate(values: &Map<String, Value>) -> Result<()> {
    if values.is_empty() || !values.iter().all(|(k, v)| valid(k, v)) {
        return Err(invalid(
            "One or more settings are outside this model’s supported range.",
        ));
    }
    Ok(())
}

fn inputs(menu: &Value) -> Vec<&str> {
    menu["ITEMS"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|i| i["TYPE"] == "T_DEVICE_V1")
        .filter_map(|i| i["NAME"].as_str())
        .filter(|s| INPUTS.contains(s))
        .collect()
}

fn snapshot(audio: &Value, input: &Value) -> Result<Value> {
    let mut values = Map::new();
    for &key in ORDER {
        let menu = if key == "current_input" { input } else { audio };
        let value = &item(menu, key)?["VALUE"];
        // A renamed or unavailable source must not block audio controls.
        // Writes still require a supported source listed in the live menu.
        if key == "current_input" {
            let raw = value
                .as_str()
                .filter(|s| !s.is_empty() && s.len() <= 128)
                .ok_or_else(|| device("Missing current input."))?;
            let input = INPUTS
                .iter()
                .find(|name| name.eq_ignore_ascii_case(raw))
                .copied()
                .unwrap_or(raw);
            values.insert(key.to_string(), json!(input));
            continue;
        }
        if !valid(key, value) {
            return Err(device(format!(
                "Unexpected {} value from the soundbar.",
                key.replace('_', " ")
            )));
        }
        values.insert(key.to_string(), value.clone());
    }
    Ok(json!({"values":values, "inputs":inputs(input)}))
}

impl Transport {
    pub async fn read(&self, auth: &str) -> Result<Value> {
        // Sequential requests reuse one TLS session on the embedded device.
        let audio = self.menu("audio", auth).await?;
        let input = self.menu("input", auth).await?;
        snapshot(&audio, &input)
    }

    pub async fn write(&self, values: Map<String, Value>, auth: &str) -> Result<Value> {
        let mut attempted = false;
        let result = async {
            for &key in ORDER {
                let Some(value) = values.get(key) else {
                    continue;
                };
                let section = if key == "current_input" {
                    "input"
                } else {
                    "audio"
                };
                let menu = self.menu(section, auth).await?;
                if section == "input" && !inputs(&menu).iter().any(|&name| name == value) {
                    return Err(invalid("That input is unavailable on this soundbar."));
                }
                let setting = item(&menu, key)?;
                if &setting["VALUE"] == value {
                    continue;
                }
                let version = hash(setting)?;
                attempted = true;
                self.modify(section, key, version, value, auth).await?;
            }
            // A SUCCESS reply can precede actual hardware changes. Retry only
            // the read once to avoid issuing any command twice.
            for attempt in 0..2 {
                let state = self.read(auth).await?;
                let mismatches: Vec<_> = values
                    .iter()
                    .filter(|(key, value)| &state["values"][key.as_str()] != *value)
                    .map(|(key, _)| key.replace('_', " "))
                    .collect();
                if mismatches.is_empty() {
                    return Ok(state);
                }
                if attempt == 1 {
                    return Err(device(format!(
                        "The soundbar didn’t confirm {}.",
                        mismatches.join(", ")
                    )));
                }
                tokio::time::sleep(Duration::from_millis(450)).await;
            }
            unreachable!()
        }
        .await;

        result.map_err(|e| if attempted { e.failed_write() } else { e })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validate_whole_batch_before_writing() {
        for data in [
            json!({}),
            json!({"eq":"Direct"}),
            json!({"av_delay":-1}),
            json!({"av_delay":9}),
            json!({"volume":-1}),
            json!({"volume":101}),
            json!({"bass":0.5}),
            json!({"center":13}),
            json!({"treble":"12"}),
            json!({"surround_sound":true}),
            json!({"volume":7, "reset_defaults":0}),
            json!({"current_input":"Cast"}),
        ] {
            assert!(validate(data.as_object().unwrap()).is_err());
        }
        validate(json!({"eq":"Music", "center":-12, "av_delay":8, "current_input":"CAST", "volume":100, "mute":"Off"}).as_object().unwrap()).unwrap();
    }

    #[test]
    fn shape_live_controls_only() {
        let (audio, input) = crate::simulations::menus();
        let data = snapshot(&audio, &input).unwrap();
        assert_eq!(data["inputs"], json!(["Optical", "HDMI-ARC"]));
        assert_eq!(data["values"].as_object().unwrap().len(), 14);
        assert_eq!(data["values"]["current_input"], "Optical");
        assert_eq!(data["values"]["volume"], 16);
        assert!(snapshot(&audio, &json!({})).is_err());
    }
}
