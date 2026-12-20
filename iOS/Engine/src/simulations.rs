//! In-memory request/response fixtures. No network or hardware required.
use super::*;
use reqwest::Request;
use std::{cell::Cell, rc::Rc};

pub fn menus() -> (Value, Value) {
    let audio = json!({"ITEMS":[
        {"CNAME":"bass","VALUE":0}, {"CNAME":"treble","VALUE":1},
        {"CNAME":"center","VALUE":2}, {"CNAME":"surround_volume","VALUE":3},
        {"CNAME":"surround_balance","VALUE":4}, {"CNAME":"subwoofer","VALUE":5},
        {"CNAME":"eq","VALUE":"Movie"}, {"CNAME":"surround_sound","VALUE":"On"},
        {"CNAME":"truvolume","VALUE":"Off"}, {"CNAME":"night_mode","VALUE":"Off"},
        {"CNAME":"av_delay","VALUE":0}, {"CNAME":"volume","VALUE":16},
        {"CNAME":"mute","VALUE":"Off"}, {"CNAME":"bluetooth_pair","VALUE":"T_ACTION_V1"}
    ]});
    let input = json!({"ITEMS":[
        {"CNAME":"current_input","VALUE":"Optical"},
        {"TYPE":"T_DEVICE_V1","NAME":"Optical"},{"TYPE":"T_DEVICE_V1","NAME":"HDMI-ARC"}
    ]});
    (audio, input)
}

fn body(req: &Request) -> Value {
    serde_json::from_slice(req.body().unwrap().as_bytes().unwrap()).unwrap()
}

fn identity(serial: Option<&'static str>) -> Transport {
    Transport::simulated(move |request| {
        assert!(!request.headers().contains_key("AUTH"));
        match request.url().path() {
            "/state/device/deviceinfo" => Ok(json!({"ITEMS":[{"CNAME":"deviceinfo","VALUE":{
                "NAME":"SB3851-D0","SETTINGS_ROOT":"audio_settings","CAPABILITIES":{"type":"sb"}
            }}]})),
            p if p.ends_with("/speaker_information") => match serial {
                None => Err(Error::auth()),
                Some(serial) => Ok(json!({"ITEMS":[{"CNAME":"serial_number","VALUE":serial}]})),
            },
            _ => panic!("unexpected request"),
        }
    })
}

#[tokio::test]
async fn reject_other_or_missing_model_after_only_unauthenticated_device_info() {
    for name in [Some("SB3851-D1"), None] {
        let mut info = json!({"SETTINGS_ROOT":"audio_settings","CAPABILITIES":{"type":"sb"}});
        if let Some(name) = name {
            info["NAME"] = json!(name);
        }
        let requested = Rc::new(Cell::new(false));
        let seen = requested.clone();
        let bar = Transport::simulated(move |req| {
            assert!(!seen.replace(true), "unexpected second request");
            assert_eq!(req.method(), "GET");
            assert_eq!(req.url().path(), "/state/device/deviceinfo");
            assert!(!req.headers().contains_key("AUTH"));
            assert!(req.body().is_none());
            Ok(json!({"ITEMS":[{"CNAME":"deviceinfo","VALUE":info}]}))
        });
        let error = bar.identify(None).await.unwrap_err();
        assert!(requested.get());
        assert_eq!(error.code, "device");
    }
}

#[tokio::test]
async fn same_bar_after_wifi_switch_and_no_downgrade() {
    let bar = identity(Some("real")).identify(None).await.unwrap();
    let id = bar["identifier"].as_str();
    assert_eq!(identity(Some("real")).identify(id).await.unwrap(), bar);
    assert_eq!(
        identity(Some("other")).identify(id).await.unwrap_err().code,
        "identity"
    );
    assert_eq!(
        identity(None).identify(id).await.unwrap_err().code,
        "identity"
    );

    let setup = identity(None).identify(None).await.unwrap();
    let limited = setup["identifier"].as_str();
    assert_eq!(
        identity(Some("real")).identify(limited).await.unwrap(),
        setup
    );
    assert_eq!(
        identity(None)
            .identify(Some("tls-unexpected"))
            .await
            .unwrap_err()
            .code,
        "identity"
    );
}

#[tokio::test]
async fn write_in_order_with_fresh_hash_and_readback() {
    let step = Rc::new(Cell::new(0));
    let counter = step.clone();
    let bar = Transport::simulated(move |request| {
        assert_eq!(request.headers()["AUTH"], "sample");
        let (mut audio, input) = menus();
        let n = counter.get();
        counter.set(n + 1);
        match n {
            0 | 2 | 4 | 5 => {
                assert!(request.url().path().ends_with("/audio"));
                assert_eq!(request.method(), "GET");
                audio["ITEMS"][6]["HASHVAL"] = json!(40 + n);
                audio["ITEMS"][0]["HASHVAL"] = json!(50 + n);
                if n >= 2 {
                    audio["ITEMS"][6]["VALUE"] = json!("Music");
                }
                if n >= 4 {
                    audio["ITEMS"][0]["VALUE"] = json!(-2);
                }
                Ok(audio)
            }
            1 => {
                assert!(request.url().path().ends_with("/audio/eq"));
                assert_eq!(
                    body(&request),
                    json!({"REQUEST":"MODIFY","HASHVAL":40,"VALUE":"Music"})
                );
                Ok(json!({}))
            }
            3 => {
                assert!(request.url().path().ends_with("/audio/bass"));
                assert_eq!(
                    body(&request),
                    json!({"REQUEST":"MODIFY","HASHVAL":52,"VALUE":-2})
                );
                Ok(json!({}))
            }
            6 => {
                assert!(request.url().path().ends_with("/input"));
                Ok(input)
            }
            _ => panic!("unexpected request"),
        }
    });
    let values = json!({"treble":1,"bass":-2,"eq":"Music"});
    let data = bar
        .write(values.as_object().unwrap().clone(), "sample", None)
        .await
        .unwrap();
    assert_eq!(data["values"]["bass"], -2);
    assert_eq!(step.get(), 7);
}

// One authenticated key batch at most. The fixture deliberately omits
// a volume HASHVAL, which does not apply to the remote-key endpoint.
fn volume_bar(steps: i8, levels: &[u8], reset_bass: bool) -> Transport {
    let levels = levels.to_vec();
    let written = Cell::new(false);
    let reads = Cell::new(0);
    let input_read = Cell::new(false);
    Transport::simulated(move |req| {
        assert_eq!(req.headers()["AUTH"], "sample");
        let (mut audio, input) = menus();
        match req.url().path() {
            "/key_command/" => {
                assert_ne!(steps, 0);
                assert!(!written.replace(true), "volume command repeated");
                assert_eq!(req.method(), "PUT");
                let code = if steps > 0 { 1 } else { 0 };
                let key = json!({"CODESET":5,"CODE":code,"ACTION":"KEYPRESS"});
                let keys = vec![key; usize::from(steps.unsigned_abs())];
                assert_eq!(body(&req), json!({"KEYLIST":keys}));
                Ok(json!({}))
            }
            p if p.ends_with("/audio") => {
                assert_eq!(req.method(), "GET");
                if written.get() {
                    let index = reads.get();
                    reads.set(index + 1);
                    audio["ITEMS"][11]["VALUE"] = json!(levels[index]);
                    if reset_bass {
                        audio["ITEMS"][0]["VALUE"] = json!(1);
                    }
                }
                Ok(audio)
            }
            p if p.ends_with("/input") => {
                assert_eq!(written.get(), steps != 0);
                assert_eq!(req.method(), "GET");
                assert!(
                    reset_bass || !input_read.replace(true),
                    "unnecessary input poll"
                );
                Ok(input)
            }
            _ => panic!("unexpected request"),
        }
    })
}

async fn set_volume(bar: &Transport, target: i64, from: Option<i64>) -> Result<Value> {
    let values = json!({"volume":target});
    bar.write(values.as_object().unwrap().clone(), "sample", from)
        .await
}

#[tokio::test(start_paused = true)]
async fn volume_catches_up_without_a_second_write() {
    let bar = volume_bar(4, &[16, 17, 19, 20], false);
    let state = set_volume(&bar, 24, Some(16)).await.unwrap();
    assert_eq!(state["values"]["volume"], 20);
    assert_eq!(state["volumeProgress"], true);
    assert_eq!(state["values"]["current_input"], "Optical");
}

#[tokio::test(start_paused = true)]
async fn volume_keys_follow_direction_and_stop_at_target() {
    for (target, steps, level) in [
        (16, 0, 16),
        (17, 1, 17),
        (20, 4, 20),
        (14, -2, 14),
        (12, -4, 12),
        (0, -4, 12),
        (31, 4, 20),
    ] {
        let bar = volume_bar(steps, &[level], false);
        let state = set_volume(&bar, target, None).await.unwrap();
        assert_eq!(state["values"]["volume"], level);
        if target == i64::from(level) {
            assert!(state.get("volumeProgress").is_none());
        } else {
            assert_eq!(state["volumeProgress"], true);
        }
    }
}

#[tokio::test(start_paused = true)]
async fn stale_muted_and_invalid_reads_never_send_volume_keys() {
    for (from, volume, mute, code) in [
        (15, json!(16), json!("Off"), "staleVolume"),
        (16, json!(16), json!("On"), "muted"),
        (16, json!(16), Value::Null, "device"),
        (16, json!(16), json!("unknown"), "device"),
        (16, Value::Null, json!("Off"), "device"),
        (16, json!(32), json!("Off"), "device"),
    ] {
        let bar = Transport::simulated(move |req| {
            assert_eq!(req.method(), "GET");
            assert!(req.url().path().ends_with("/audio"));
            Ok(json!({"ITEMS":[{"CNAME":"volume", "VALUE":volume},{"CNAME":"mute","VALUE":mute}]}))
        });
        let error = set_volume(&bar, 24, Some(from)).await.unwrap_err();
        assert_eq!(error.code, code);
        assert!(!error.partial);
    }
}

#[tokio::test(start_paused = true)]
async fn failed_key_batch_is_not_replayed() {
    let attempted = Rc::new(Cell::new(false));
    let sent = attempted.clone();
    let bar = Transport::simulated(move |req| {
        assert!(!sent.get(), "unexpected request after an ambiguous failure");
        if req.method() == "GET" {
            return Ok(menus().0);
        }
        assert_eq!(req.url().path(), "/key_command/");
        sent.set(true);
        Err(Error::new("offline", "lost reply"))
    });
    let error = set_volume(&bar, 23, Some(16)).await.unwrap_err();
    assert_eq!(error.code, "offline");
    assert!(attempted.get() && error.partial);
}

#[tokio::test(start_paused = true)]
async fn stuck_volume_returns_the_last_real_level_in_bounded_time() {
    for levels in [&[16, 16, 17, 17], &[16, 16, 16, 16], &[21, 21, 21, 21]] {
        let bar = volume_bar(4, levels, false);
        let start = tokio::time::Instant::now();
        let state = set_volume(&bar, 24, Some(16)).await.unwrap();
        assert_eq!(state["values"]["volume"], levels[3]);
        assert!(state.get("volumeProgress").is_none());
        assert!(start.elapsed() <= std::time::Duration::from_millis(1500));
    }
}

#[tokio::test(start_paused = true)]
async fn pending_volume_does_not_mask_other_mismatches() {
    let bar = volume_bar(4, &[16, 17], true);
    let values = json!({"volume":24,"bass":0});
    let error = bar
        .write(values.as_object().unwrap().clone(), "sample", Some(16))
        .await
        .unwrap_err();
    assert!(error.partial);
    assert!(error.message.contains("bass"));
}

#[tokio::test(start_paused = true)]
async fn pending_volume_still_rejects_invalid_readback() {
    let bar = volume_bar(4, &[16, 32], false);
    let error = set_volume(&bar, 24, Some(16)).await.unwrap_err();
    assert!(error.partial);
    assert!(error.message.contains("Unexpected volume"));
}

#[tokio::test]
async fn rejected_changes_are_reported_as_partial() {
    let bar = Transport::simulated(|req| {
        if req.method() == "GET" {
            return Ok(json!({"ITEMS":[{"CNAME":"bass","HASHVAL":5,"VALUE":0}]}));
        }
        Err(Error::auth())
    });
    let values = json!({"bass":1});
    let error = bar
        .write(values.as_object().unwrap().clone(), "sample", None)
        .await
        .unwrap_err();
    assert_eq!(error.code, "auth");
    assert!(error.partial);
}

#[tokio::test(start_paused = true)]
async fn setup_network_vanishing_is_pending() {
    let bar = Transport::simulated(|req| {
        assert_eq!(req.headers()["AUTH"], "test");
        if req.method() == "GET" {
            return Ok(json!({"ITEMS":[
                {"CNAME":"start_ap_search","HASHVAL":10,"TYPE":"T_ACTION_V1"},
                {"CNAME":"current_access_point","HASHVAL":11},
                {"CNAME":"set_wifi_password","HASHVAL":12}
            ]}));
        }
        let data = body(&req);
        match req.url().path().rsplit('/').next().unwrap() {
            "start_ap_search" => assert_eq!(data["REQUEST"], "ACTION"),
            "current_access_point" => assert_eq!(data["VALUE"], json!([{"NAME":"My network"}])),
            "set_wifi_password" => {
                assert_eq!(data["VALUE"], "sample value");
                return Err(Error::new("offline", "test offline"));
            }
            _ => panic!("unexpected request"),
        }
        Ok(json!({}))
    });
    let out = bar
        .join(
            "My network",
            "sample value",
            "test",
            Ipv4Addr::new(192, 168, 1, 1),
        )
        .await
        .unwrap();
    assert_eq!(out, json!({"pending":true}));
}

#[tokio::test]
async fn pair_with_physical_button() {
    const DEVICE_ID: &str = "vizi-0123456789abcdef";
    let bar = Transport::simulated(|req| {
        let data = body(&req);
        assert!(!req.headers().contains_key("AUTH"));
        assert_eq!(data["DEVICE_ID"], DEVICE_ID);
        if req.url().path() == "/pairing/start" {
            return Ok(json!({"ITEM":{"PAIRING_REQ_TOKEN":2345678901_i64,"CHALLENGE_TYPE":6}}));
        }
        assert_eq!(req.url().path(), "/pairing/pair");
        assert_eq!(data["RESPONSE_VALUE"], "0000");
        assert_eq!(data["PAIRING_REQ_TOKEN"], 2345678901_i64);
        Ok(json!({"ITEM":{"AUTH_TOKEN":"sample"}}))
    });
    let start = bar.start(DEVICE_ID).await.unwrap();
    let result = bar
        .confirm(start["token"].as_i64().unwrap(), 6, DEVICE_ID)
        .await
        .unwrap();
    assert_eq!(result["auth"], "sample");
}
