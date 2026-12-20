//! The bar presents an old Vizio certificate that isn't valid for its LAN IP.
//! Trust on first use. Pin that leaf for the lifetime of a command, and compare
//! the saved device identifier (leaf + hardware serial) before sending secrets.
use crate::{device, Error, Result};
use reqwest::{Client, RequestBuilder};
use ring::digest::{digest, SHA256};
use rustls::{
    client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier},
    crypto::{verify_tls12_signature, verify_tls13_signature, CryptoProvider},
    pki_types::{CertificateDer, ServerName, UnixTime},
    ClientConfig, DigitallySignedStruct, Error as TlsError, SignatureScheme,
};
use serde_json::Value;
use std::{
    net::Ipv4Addr,
    sync::{Arc, OnceLock},
    time::Duration,
};

// The SB3851-D0 negotiates TLS 1.2. The ring backend ships with reqwest
// and supports the device's signature algorithms and cipher suites.
#[allow(deprecated)]
fn provider() -> CryptoProvider {
    rustls::crypto::ring::default_provider()
}

#[derive(Default, Debug)]
struct Pin(OnceLock<ring::digest::Digest>);

impl ServerCertVerifier for Pin {
    fn verify_server_cert(
        &self,
        leaf: &CertificateDer<'_>,
        _: &[CertificateDer<'_>],
        _: &ServerName<'_>,
        _: &[u8],
        _: UnixTime,
    ) -> std::result::Result<ServerCertVerified, TlsError> {
        let fingerprint = digest(&SHA256, leaf);
        if self.0.get_or_init(|| fingerprint).as_ref() == fingerprint.as_ref() {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(TlsError::General("Certificate changed".into()))
        }
    }

    fn verify_tls12_signature(
        &self,
        msg: &[u8],
        cert: &CertificateDer<'_>,
        signature: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, TlsError> {
        verify_tls12_signature(
            msg,
            cert,
            signature,
            &provider().signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        msg: &[u8],
        cert: &CertificateDer<'_>,
        signature: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, TlsError> {
        verify_tls13_signature(
            msg,
            cert,
            signature,
            &provider().signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

pub struct Transport {
    base: String,
    http: Client,
    pin: Arc<Pin>,
    #[cfg(test)]
    responder: Option<Box<dyn Fn(reqwest::Request) -> Result<Value>>>,
}

impl Transport {
    pub fn new(ip: Ipv4Addr) -> Result<Self> {
        let pin = Arc::new(Pin::default());
        let tls = ClientConfig::builder_with_provider(Arc::new(provider()))
            .with_safe_default_protocol_versions()
            .map_err(|_| device("Unable to configure TLS."))?
            .dangerous()
            .with_custom_certificate_verifier(pin.clone())
            .with_no_client_auth();
        let http = Client::builder()
            // Never automatically replay a non-idempotent remote key batch.
            .retry(reqwest::retry::never())
            .no_proxy()
            .redirect(reqwest::redirect::Policy::none())
            .https_only(true)
            .use_preconfigured_tls(tls)
            .connect_timeout(Duration::from_secs(4))
            .timeout(Duration::from_secs(7))
            .build()
            .map_err(|_| device("Couldn’t start a secure connection."))?;
        Ok(Self {
            base: format!("https://{ip}:9000"),
            http,
            pin,
            #[cfg(test)]
            responder: None,
        })
    }

    #[cfg(test)]
    pub fn simulated(responder: impl Fn(reqwest::Request) -> Result<Value> + 'static) -> Self {
        let mut client = Self::new(Ipv4Addr::LOCALHOST).unwrap();
        client.pin.0.set(digest(&SHA256, b"fixture")).unwrap();
        client.responder = Some(Box::new(responder));
        client
    }

    pub fn identifier(&self, serial: Option<&str>) -> Result<String> {
        let cert = self
            .pin
            .0
            .get()
            .ok_or_else(|| device("Missing device certificate."))?;
        let hex = |bytes: &[u8]| bytes.iter().map(|b| format!("{b:02x}")).collect::<String>();
        match serial {
            Some(serial) => {
                let bytes = [cert.as_ref(), serial.as_bytes()].concat();
                Ok(hex(digest(&SHA256, &bytes).as_ref()))
            }
            None => Ok(format!("tls-{}", hex(cert.as_ref()))),
        }
    }

    pub async fn get(&self, path: &str, auth: Option<&str>) -> Result<Value> {
        self.send(self.http.get(format!("{}{path}", self.base)), auth)
            .await
    }

    pub async fn put(&self, path: &str, body: Value, auth: Option<&str>) -> Result<Value> {
        self.send(
            self.http.put(format!("{}{path}", self.base)).json(&body),
            auth,
        )
        .await
    }

    async fn send(&self, mut request: RequestBuilder, auth: Option<&str>) -> Result<Value> {
        if let Some(auth) = auth {
            request = request.header("AUTH", auth);
        }
        #[cfg(test)]
        if let Some(responder) = &self.responder {
            return responder(request.build().unwrap());
        }
        let offline = || {
            Error::new(
                "offline",
                "Can’t reach the soundbar. Wake it up and check your Wi-Fi.",
            )
        };
        let mut response = request.send().await.map_err(|_| offline())?;
        let status = response.status();
        if matches!(status.as_u16(), 401 | 403) {
            return Err(Error::auth());
        }
        // Limit untrusted responses, including chunked bodies. Never forward
        // the raw server message (it might contain the password or token).
        let mut bytes = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|_| offline())? {
            if bytes.len() + chunk.len() > 512 * 1024 {
                return Err(device("Unexpected response from this address."));
            }
            bytes.extend_from_slice(&chunk);
        }
        let data: Value = serde_json::from_slice(&bytes)
            .map_err(|_| device("This address didn’t return a SmartCast response."))?;
        check_result(&data, status.is_success())?;
        Ok(data)
    }
}

fn check_result(data: &Value, http_ok: bool) -> Result<()> {
    match data["STATUS"]["RESULT"].as_str().unwrap_or("") {
        "SUCCESS" if http_ok => Ok(()),
        "BLOCKED" => Err(Error::new("blocked", "Pairing paused. Wait one minute before trying again.")),
        "CHALLENGE_INCORRECT" | "CHALLENGE_EXPIRED" | "INVALID_PAIRING_REQ_TOKEN" =>
            Err(Error::new("challenge", "Start pairing again. Press Volume Up on the bar as soon as it beeps, then confirm.")),
        s if s.contains("AUTH") || s.contains("DENIED") || s.contains("PAIRING_REQUIRED") => Err(Error::auth()),
        "HASHVAL_ERROR" | "INVALID_HASHVAL" | "HASHVAL_INVALID" =>
            Err(device("The setting changed on the soundbar. Refresh and try again.")),
        _ => Err(device("The soundbar declined the request.")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reject_changed_leaf() {
        let pin = Pin::default();
        let verify = |cert: &[u8]| {
            pin.verify_server_cert(
                &CertificateDer::from(cert),
                &[],
                &ServerName::try_from("soundbar.local").unwrap(),
                &[],
                UnixTime::now(),
            )
        };
        verify(b"one").unwrap();
        verify(b"one").unwrap();
        assert!(verify(b"two").is_err());
    }

    #[test]
    fn validates_api_and_http_status() {
        let ok = json!({"STATUS":{"RESULT":"SUCCESS"}});
        check_result(&ok, true).unwrap();
        assert!(check_result(&ok, false).is_err());
        assert!(check_result(&json!({}), true).is_err());
        for (reason, code) in [
            ("INVALID_AUTH_TOKEN", "auth"),
            ("BLOCKED", "blocked"),
            ("CHALLENGE_INCORRECT", "challenge"),
            ("FAILED", "device"),
        ] {
            assert_eq!(
                check_result(&json!({"STATUS":{"RESULT":reason}}), true)
                    .unwrap_err()
                    .code,
                code
            );
        }
    }
}
