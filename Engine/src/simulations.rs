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
        .write(values.as_object().unwrap().clone(), "sample")
        .await
        .unwrap();
    assert_eq!(data["values"]["bass"], -2);
    assert_eq!(step.get(), 7);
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
        .write(values.as_object().unwrap().clone(), "sample")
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
    let start = bar.start().await.unwrap();
    let result = bar
        .confirm(start["token"].as_i64().unwrap(), 6)
        .await
        .unwrap();
    assert_eq!(result["auth"], "sample");
}
