//! The C interface's tests, over an API on a temporary folder with a fake Scryfall (no
//! live services).

use std::ffi::{CStr, CString};
use std::sync::Arc;

use serde_json::Value;
use tcgbinder_core::collection::Store;
use tcgbinder_core::service::GameService;
use tcgbinder_core::settings::SettingsStore;
use tcgbinder_mtg::{ID, Magic, mtgjson, testing};

use super::*;

/// Calls `tcgb_request` as the app does and returns the status, body and content type.
fn call(core: &TCGBCore, method: &str, path: &str, body: &str) -> (i32, Vec<u8>, Option<String>) {
    let (m, p) = (CString::new(method).unwrap(), CString::new(path).unwrap());
    let r =
        unsafe { tcgb_request(core, m.as_ptr(), p.as_ptr(), if body.is_empty() { std::ptr::null() } else { body.as_ptr() }, body.len()) };
    let bytes = if r.body.is_null() { Vec::new() } else { unsafe { std::slice::from_raw_parts(r.body, r.body_len) }.to_vec() };
    let kind = (!r.content_type.is_null()).then(|| unsafe { CStr::from_ptr(r.content_type) }.to_string_lossy().into_owned());
    let status = r.status;
    unsafe { tcgb_response_free(r) };
    (status, bytes, kind)
}

#[test]
fn requests_through_the_c_interface() {
    let (scryfall, fake) = testing::search_server();
    let g = Magic::with_clients(scryfall, mtgjson::Client::new(&fake.url));
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path().join("collection.json"), ID).unwrap();
    let svc = Arc::new(GameService::from_store(Box::new(g), store).unwrap());
    let api = Api::new("TCG Binder", "test", Client::Phone, Arc::new(SettingsStore::memory()), vec![svc]);
    let core = TCGBCore::from_api(api);

    let (status, body, kind) = call(&core, "GET", "/api/info", "");
    assert_eq!(status, 200);
    assert!(kind.unwrap().starts_with("application/json"));
    let info: Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(info["client"], "phone");

    // A change goes through: the app's requests count as its own page's.
    let (status, body, _) = call(&core, "PUT", "/api/settings", r#"{"theme":"dark"}"#);
    assert_eq!(status, 200, "{}", String::from_utf8_lossy(&body));
    let (_, body, _) = call(&core, "GET", "/api/settings", "");
    assert_eq!(serde_json::from_slice::<Value>(&body).unwrap()["settings"]["theme"], "dark");

    let (status, _, _) = call(&core, "GET", "/api/no-such-thing", "");
    assert_eq!(status, 404);
    // A path that isn't a URL is a 400, not a crash.
    let (status, _, _) = call(&core, "GET", "not a path", "");
    assert_eq!(status, 400);
}

#[test]
fn open_reports_why_it_failed() {
    let mut error = std::ptr::null_mut();
    let core = unsafe { tcgb_open(std::ptr::null(), std::ptr::null(), &mut error) };
    assert!(core.is_null());
    assert_eq!(unsafe { CStr::from_ptr(error) }.to_str().unwrap(), "no local folder given");
    unsafe { tcgb_string_free(error) };
    unsafe { tcgb_close(std::ptr::null_mut()) }; // harmless
}
