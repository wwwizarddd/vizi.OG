use crate::{device, hash, invalid, item, Error, Result, Transport};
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
    // SmartCast can advertise a trim range for master volume. The 0–31
    // soundbar volume scale is separate from the signed channel trims.
    match key {
        "eq" => matches!(value.as_str(), Some("Movie" | "Music")),
        "surround_sound" | "truvolume" | "night_mode" | "mute" => {
            matches!(value.as_str(), Some("On" | "Off"))
        }
        "current_input" => value.as_str().is_some_and(|x| INPUTS.contains(&x)),
        "volume" => matches!(value.as_i64(), Some(0..=31)),
        "av_delay" => matches!(value.as_i64(), Some(0..=8)),
        "bass" | "treble" | "center" | "surround_volume" | "surround_balance" | "subwoofer" => {
            matches!(value.as_i64(), Some(-12..=12))
        }
        _ => false,
    }
}

pub fn validate(values: &Map<String, Value>) -> Result<()> {
    if values.contains_key("volume") && values.contains_key("mute") {
        return Err(invalid("Change mute and volume separately."));
    }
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

// Some audio models acknowledge a volume MODIFY without moving the level.
// Use one bounded KEYLIST, then require verified progress before Swift can
// decide whether to request another batch. See vizaio protocol notes §33.
fn volume_batch(menu: &Value, target: &Value, from: Option<i64>) -> Result<Option<(i64, Value)>> {
    let current = item(menu, "volume")?["VALUE"]
        .as_i64()
        .filter(|v| (0..=31).contains(v))
        .ok_or_else(|| device("Unexpected volume value from the soundbar."))?;
    let target = target
        .as_i64()
        .filter(|v| (0..=31).contains(v))
        .ok_or_else(|| invalid("Volume must be between 0 and 31."))?;
    if from.is_some_and(|expected| expected != current) {
        return Err(Error::new(
            "staleVolume",
            "Volume changed on the soundbar. Check the new level before adjusting it.",
        ));
    }
    match item(menu, "mute")?["VALUE"].as_str() {
        Some("On") => {
            return Err(Error::new(
                "muted",
                "Unmute the soundbar before changing the volume.",
            ))
        }
        Some("Off") => (),
        _ => return Err(device("Unexpected mute value from the soundbar.")),
    }
    let steps = (target - current).clamp(-4, 4);
    if steps == 0 {
        return Ok(None);
    }
    let key = json!({"CODESET":5, "CODE":if steps > 0 { 1 } else { 0 }, "ACTION":"KEYPRESS"});
    let keys = vec![key; steps.unsigned_abs() as usize];
    Ok(Some((current + steps, json!({"KEYLIST":keys}))))
}

impl Transport {
    pub async fn read(&self, auth: &str) -> Result<Value> {
        // Sequential requests reuse one TLS session on the embedded device.
        let audio = self.menu("audio", auth).await?;
        let input = self.menu("input", auth).await?;
        snapshot(&audio, &input)
    }

    pub async fn write(
        &self,
        mut values: Map<String, Value>,
        auth: &str,
        volume_from: Option<i64>,
    ) -> Result<Value> {
        validate(&values)?;
        let mut attempted = false;
        let result = async {
            let mut volume_written = false;
            let mut intermediate = None;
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
                if key == "volume" {
                    if let Some((next, body)) = volume_batch(&menu, value, volume_from)? {
                        attempted = true;
                        self.put("/key_command/", body, Some(auth)).await?;
                        volume_written = true;
                        if value.as_i64() != Some(next) {
                            intermediate = Some(next);
                            values.insert(key.to_owned(), json!(next));
                        }
                    }
                    continue;
                }
                let setting = item(&menu, key)?;
                if &setting["VALUE"] == value {
                    continue;
                }
                let version = hash(setting)?;
                attempted = true;
                self.modify(section, key, version, value, auth).await?;
            }

            let mut state = self.confirm_write(&values, auth, volume_written).await?;
            if let Some(next) = intermediate {
                if state["values"]["volume"] == next && state["values"]["mute"] == "Off" {
                    state["volumeProgress"] = json!(true);
                }
            }
            Ok(state)
        }
        .await;

        result.map_err(|e| if attempted { e.failed_write() } else { e })
    }

    async fn confirm_write(
        &self,
        values: &Map<String, Value>,
        auth: &str,
        volume_written: bool,
    ) -> Result<Value> {
        // A SUCCESS reply can precede the new level. Recheck only the
        // readback, never repeat a MODIFY or remote key batch.
        let mut audio = self.menu("audio", auth).await?;
        let mut input = self.menu("input", auth).await?;
        let deadline = tokio::time::Instant::now() + Duration::from_millis(1500);
        let mut attempt = 0;
        loop {
            let state = snapshot(&audio, &input)?;
            let mismatches: Vec<_> = values
                .iter()
                .filter(|(key, value)| &state["values"][key.as_str()] != *value)
                .map(|(key, _)| key.replace('_', " "))
                .collect();
            if mismatches.is_empty() {
                return Ok(state);
            }
            if volume_written && mismatches == ["volume"] {
                // Let Swift reconcile the actual level with newer taps
                // instead of failing the entire queue on a slow readback.
                let Some(&delay) = [200, 400, 600].get(attempt) else {
                    return Ok(state);
                };
                let poll = async {
                    tokio::time::sleep(Duration::from_millis(delay)).await;
                    self.menu("audio", auth).await
                };
                let Ok(next) = tokio::time::timeout_at(deadline, poll).await else {
                    return Ok(state);
                };
                audio = next?;
            } else if attempt == 0 {
                tokio::time::sleep(Duration::from_millis(450)).await;
                audio = self.menu("audio", auth).await?;
                input = self.menu("input", auth).await?;
            } else {
                return Err(device(format!(
                    "The soundbar didn’t confirm {}.",
                    mismatches.join(", ")
                )));
            }
            attempt += 1;
        }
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
            json!({"volume":32}),
            json!({"volume":8,"mute":"Off"}),
            json!({"volume":8,"mute":"On"}),
            json!({"bass":0.5}),
            json!({"center":13}),
            json!({"treble":"12"}),
            json!({"surround_sound":true}),
            json!({"volume":7, "reset_defaults":0}),
            json!({"current_input":"Cast"}),
        ] {
            assert!(validate(data.as_object().unwrap()).is_err());
        }
        validate(
            json!({"eq":"Music", "center":-12, "av_delay":8, "current_input":"CAST", "volume":31})
                .as_object()
                .unwrap(),
        )
        .unwrap();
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
