//! The C interface the iPhone app (`ios/`, SwiftUI) calls TCG Binder through: open the
//! app's data, answer requests to the same JSON API the desktop and web apps use, and
//! close it. The header is `include/tcgbinder.h`.
//!
//! The app answers each request on a background thread; nothing here may run on the
//! main thread, since requests wait on files and the network.

use std::ffi::{CStr, CString, c_char};
use std::path::PathBuf;

use tcgbinder_api::{Api, CLIENT_HEADER, Client};
use tcgbinder_app::{App, Options, open};

/// An open TCG Binder: the API over the app's games, and the app holding them.
pub struct TCGBCore {
    api: Api,
    app: Option<App>,
}

/// One API answer, for `tcgb_response_free`.
#[repr(C)]
pub struct TCGBResponse {
    pub status: i32,
    pub body: *mut u8,
    pub body_len: usize,
    pub content_type: *mut c_char,
}

fn string(s: *const c_char) -> Option<String> {
    (!s.is_null()).then(|| unsafe { CStr::from_ptr(s) }.to_string_lossy().into_owned())
}

fn c_string(s: &str) -> *mut c_char {
    CString::new(s.replace('\0', "")).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

impl TCGBCore {
    /// Wraps an API (the tests use one over fake games).
    pub fn from_api(api: Api) -> TCGBCore {
        TCGBCore { api, app: None }
    }

    /// Answers one request, as the desktop app's `tcgb://` scheme does. The app is
    /// the only caller, so it counts as the app's own page (`CLIENT_HEADER`).
    pub fn request(&self, method: &str, path: &str, body: Vec<u8>) -> tcgbinder_api::Response {
        let req = http::Request::builder().method(method).uri(path).header(CLIENT_HEADER, "ios").body(body);
        match req {
            Ok(req) => self.api.handle(&req),
            Err(e) => http::Response::builder().status(400).body(format!("bad request: {e}").into_bytes()).unwrap(),
        }
    }
}

/// Opens TCG Binder: see `tcgb_open` in the header.
///
/// # Safety
/// `local_dir` and `export_dir` are NUL-terminated strings (`export_dir` may be NULL);
/// `error` is NULL or points to a `char *` to set.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tcgb_open(local_dir: *const c_char, export_dir: *const c_char, error: *mut *mut c_char) -> *mut TCGBCore {
    let fail = |message: &str| {
        if !error.is_null() {
            unsafe { *error = c_string(message) };
        }
        std::ptr::null_mut()
    };
    let Some(local) = string(local_dir) else { return fail("no local folder given") };
    match open(&Options::default(), PathBuf::from(local), "phone", false) {
        Ok(app) => {
            let api = app.api(Client::Phone, string(export_dir).map(PathBuf::from));
            Box::into_raw(Box::new(TCGBCore { api, app: Some(app) }))
        }
        Err(e) => fail(&e.to_string()),
    }
}

/// Answers one API request: see `tcgb_request` in the header.
///
/// # Safety
/// `core` came from `tcgb_open` and isn't closed; `method` and `path` are NUL-terminated;
/// `body` points to `body_len` bytes (or is NULL with `body_len` 0).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tcgb_request(
    core: *const TCGBCore,
    method: *const c_char,
    path: *const c_char,
    body: *const u8,
    body_len: usize,
) -> TCGBResponse {
    let core = unsafe { &*core };
    let body = if body.is_null() || body_len == 0 { Vec::new() } else { unsafe { std::slice::from_raw_parts(body, body_len) }.to_vec() };
    let res = core.request(&string(method).unwrap_or_default(), &string(path).unwrap_or_default(), body);
    let content_type =
        res.headers().get(http::header::CONTENT_TYPE).and_then(|v| v.to_str().ok()).map(c_string).unwrap_or(std::ptr::null_mut());
    let status = res.status().as_u16() as i32;
    let bytes = res.into_body().into_boxed_slice();
    let body_len = bytes.len();
    TCGBResponse { status, body: Box::into_raw(bytes) as *mut u8, body_len, content_type }
}

/// Frees an answer from `tcgb_request`.
///
/// # Safety
/// `response` came from `tcgb_request` and isn't freed yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tcgb_response_free(response: TCGBResponse) {
    if !response.body.is_null() {
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(response.body, response.body_len)) });
    }
    unsafe { tcgb_string_free(response.content_type) };
}

/// Frees a string this library returned.
///
/// # Safety
/// `s` is NULL or came from this library and isn't freed yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tcgb_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

/// Closes TCG Binder: see `tcgb_close` in the header.
///
/// # Safety
/// `core` came from `tcgb_open` and isn't closed yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tcgb_close(core: *mut TCGBCore) {
    if core.is_null() {
        return;
    }
    let core = unsafe { Box::from_raw(core) };
    if let Some(app) = &core.app {
        for g in &app.games {
            g.stop();
        }
    }
    tracing::info!("closed");
}

#[cfg(test)]
mod tests;
