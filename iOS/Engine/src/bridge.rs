//! Blocking C entry point called on a Swift worker queue. Bytes never cross
//! process boundaries, and the reply must be released by this library.
use crate::{command, device, invalid, run, Error, Result, MAX_REQUEST};
use serde_json::Value;
use std::{
    ffi::{c_char, CString},
    panic::catch_unwind,
    ptr, slice,
};

fn execute(bytes: &[u8]) -> Result<Value> {
    let cmd = command(bytes)?;
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| device("Couldn’t start the SmartCast engine."))?;
    runtime.block_on(run(cmd))
}

/// Returns a newly allocated NUL-terminated UTF-8 JSON response, or null if
/// the engine failed unexpectedly. Call `viziog_free` when done.
///
/// # Safety
/// A non-null `request` must point to `length` readable bytes that remain
/// valid and unmodified until this synchronous call returns.
#[no_mangle]
pub unsafe extern "C" fn viziog_call(request: *const u8, length: usize) -> *mut c_char {
    catch_unwind(|| {
        let result = if request.is_null() || length == 0 || length > MAX_REQUEST {
            Err(invalid("Invalid soundbar command size."))
        } else {
            // SAFETY: caller owns this buffer for the duration of the call.
            execute(unsafe { slice::from_raw_parts(request, length) })
        };
        let reply = result.unwrap_or_else(Error::reply);
        CString::new(reply.to_string()).map_or(ptr::null_mut(), CString::into_raw)
    })
    .unwrap_or(ptr::null_mut())
}

/// # Safety
/// Only pass null or an unmodified, not-yet-freed result of `viziog_call`.
/// The pointer must never be used after this call.
#[no_mangle]
pub unsafe extern "C" fn viziog_free(response: *mut c_char) {
    if !response.is_null() {
        // SAFETY: this reverses CString::into_raw from viziog_call.
        drop(unsafe { CString::from_raw(response) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CStr;

    // All requests in these fixtures must fail before opening a connection.
    fn response(input: &[u8]) -> Value {
        unsafe {
            let ptr = viziog_call(input.as_ptr(), input.len());
            assert!(!ptr.is_null());
            let reply: Value = serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()).unwrap();
            viziog_free(ptr);
            reply
        }
    }

    #[test]
    fn handles_edge_buffers_and_preserves_json_errors() {
        unsafe {
            let ptr = viziog_call(ptr::null(), 1);
            assert!(!ptr.is_null());
            assert!(CStr::from_ptr(ptr).to_str().unwrap().contains("invalid"));
            viziog_free(ptr);
            viziog_free(ptr::null_mut());
        }
        for input in [
            &b""[..],
            &[0xff, 0xfe],
            &[0; MAX_REQUEST + 1],
            br#"{"op":"probe","ip":"127.0.0.1"}"#,
            br#"{"op":"read","ip":"192.168.1.1","auth":"hidden"}"#,
            br#"{"op":"pairStart","ip":"192.168.1.1","identifier":"a","clientID":"bad"}"#,
        ] {
            let reply = response(input);
            assert_eq!(reply["ok"], false);
            assert_eq!(reply["partial"], false);
            assert_eq!(reply["code"], "invalid");
            assert!(!reply.to_string().contains("hidden"));
        }
        assert_eq!(
            response(br#"{"op":"read","ip":"10.0.0.1"}"#)["code"],
            "auth"
        );
    }

    #[test]
    fn pairing_id_is_local_to_the_phone() {
        use crate::pairing_id;
        let valid = "vizi-0123456789abcdef";
        assert_eq!(pairing_id(Some(valid)).unwrap(), valid);
        assert!(pairing_id(Some("vizio-control-rs-0001")).is_err());
        assert!(pairing_id(Some("vizi-123")).is_err());
        assert!(pairing_id(None).is_err());
    }
}
