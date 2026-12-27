//! Fake HTTP servers for tests (with the `testing` feature, for every crate's tests): a
//! handler answers each request, and every request is recorded. Each game's crate builds
//! its fake catalog on these.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

/// A request as the handler sees it.
pub struct Request {
    pub path: String,
    pub query: HashMap<String, String>,
    pub body: Vec<u8>,
}

/// The handler's answer.
pub struct Reply {
    pub status: u16,
    pub body: Vec<u8>,
}

impl Reply {
    pub fn json(v: &impl serde::Serialize) -> Reply {
        Reply { status: 200, body: serde_json::to_vec(v).unwrap() }
    }
    pub fn bytes(b: Vec<u8>) -> Reply {
        Reply { status: 200, body: b }
    }
    pub fn status(status: u16, body: &str) -> Reply {
        Reply { status, body: body.as_bytes().to_vec() }
    }
    pub fn not_found() -> Reply {
        Reply::status(404, r#"{"object":"error","code":"not_found"}"#)
    }
}

/// A running fake server. It stops when the test process ends.
pub struct FakeServer {
    pub url: String,
    /// Every request's path and query, in order.
    pub calls: Arc<Mutex<Vec<String>>>,
}

impl FakeServer {
    pub fn start(handler: impl Fn(&Request) -> Reply + Send + 'static) -> FakeServer {
        let server = tiny_http::Server::http("127.0.0.1:0").unwrap();
        let url = format!("http://{}", server.server_addr());
        let calls = Arc::new(Mutex::new(Vec::new()));
        let log = calls.clone();
        std::thread::spawn(move || {
            for mut req in server.incoming_requests() {
                let full = req.url().to_string();
                log.lock().unwrap().push(full.clone());
                let (path, qs) = full.split_once('?').unwrap_or((&full, ""));
                let mut body = Vec::new();
                let _ = req.as_reader().read_to_end(&mut body);
                let r = Request {
                    path: url::form_urlencoded::parse(path.as_bytes()).map(|(k, _)| k.into_owned()).next().unwrap_or_default(),
                    query: url::form_urlencoded::parse(qs.as_bytes()).into_owned().collect(),
                    body,
                };
                let reply = handler(&r);
                let _ = req.respond(tiny_http::Response::from_data(reply.body).with_status_code(reply.status));
            }
        });
        FakeServer { url, calls }
    }
}
