//! The TCG Binder app: the Tauri desktop and iPhone app, and (on desktop) the `--web`
//! server. Every front end runs the same UI (the `ui` folder) against the same API
//! (`tcgbinder-api`): the app serves both through its own `tcgb://` URL scheme, and
//! `--web` serves them over HTTP.

#[cfg(desktop)]
pub mod web;

use std::sync::Arc;

use tauri::{Manager, WebviewUrl, WebviewWindowBuilder};

use tcgbinder_api::{Api, Client};
pub use tcgbinder_app::{APP_NAME, App, LOG_FILE, Options, StartError, games, open};

/// The URL scheme the app serves its UI and API on.
const SCHEME: &str = "tcgb";

/// What the app's URL scheme serves: the API, or (when the data couldn't be opened) a
/// page saying why.
enum Served {
    Api(Arc<Api>),
    Failed(String),
}

/// The page shown when the app can't start.
fn failure_page(message: &str) -> tcgbinder_api::Response {
    let escaped = message.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
    let html = format!(
        "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><title>{APP_NAME}</title>\
         <body style='font:16px system-ui;margin:0;display:grid;place-items:center;height:100vh;text-align:center'>\
         <div><h1 style='font-size:20px'>{APP_NAME} can't start</h1><p>{escaped}</p></div>"
    );
    http::Response::builder().header("Content-Type", "text/html; charset=utf-8").body(html.into_bytes()).unwrap()
}

/// Runs the app's window until it is closed.
pub fn run(opts: Options) {
    let builder = tauri::Builder::default();
    // Opening the app again shows the window that's already open.
    #[cfg(desktop)]
    let builder = builder
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }))
        .plugin(tauri_plugin_dialog::init());
    builder
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .register_asynchronous_uri_scheme_protocol(SCHEME, |ctx, request, responder| {
            let served = ctx.app_handle().state::<Served>();
            match served.inner() {
                Served::Api(api) => {
                    let api = api.clone();
                    // API calls block on files and the network: answer off the UI thread.
                    std::thread::spawn(move || responder.respond(api.handle(&request)));
                }
                Served::Failed(msg) => responder.respond(failure_page(msg)),
            }
        })
        .setup(move |app| {
            let paths = app.path();
            let local = paths.app_data_dir()?;
            let (client, export_dir) = if cfg!(mobile) {
                // Documents shows in the Files app (Info.ios.plist).
                (Client::Phone, paths.document_dir().ok())
            } else {
                (Client::Desktop, paths.download_dir().ok())
            };
            let served = match open(&opts, local, if cfg!(mobile) { "phone" } else { "desktop" }, cfg!(desktop)) {
                Ok(started) => {
                    for g in &started.games {
                        g.set_alert_hook(alert_notifier(app.handle().clone()));
                    }
                    let api = started.api(client, export_dir).with_url_opener(link_opener(app.handle().clone()));
                    #[cfg(desktop)]
                    let api = desktop_hooks(api, app.handle().clone());
                    let api = Arc::new(api);
                    app.manage(started);
                    Served::Api(api)
                }
                Err(e) => {
                    eprintln!("tcgbinder: {e}");
                    Served::Failed(match e {
                        StartError::Running(..) => format!("{APP_NAME} is already running. Switch to the open window to keep working."),
                        other => other.to_string(),
                    })
                }
            };
            app.manage(served);
            let url = if cfg!(any(windows, target_os = "android")) {
                format!("http://{SCHEME}.localhost/")
            } else {
                format!("{SCHEME}://localhost/")
            };
            let window = WebviewWindowBuilder::new(app, "main", WebviewUrl::CustomProtocol(url.parse()?));
            #[cfg(desktop)]
            let window = window.title(APP_NAME).inner_size(1200.0, 800.0).min_inner_size(380.0, 500.0);
            window.build()?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running TCG Binder");
    tracing::info!("exiting");
}

/// Opens a link in the system's browser: the web view drops links that would open a
/// new window, such as View on Scryfall.
fn link_opener(app: tauri::AppHandle) -> tcgbinder_api::OpenUrl {
    use tauri_plugin_opener::OpenerExt;
    Arc::new(move |url| app.opener().open_url(url, None::<&str>).map_err(|e| anyhow::anyhow!("{e}")))
}

/// Posts a price alert as a system notification.
fn alert_notifier(app: tauri::AppHandle) -> tcgbinder_core::service::AlertHook {
    use tauri_plugin_notification::NotificationExt;
    Box::new(move |_game, w| {
        let price = |v: f64| format!("${v:.2}");
        let now = w.price().map(price).unwrap_or_default();
        let was = if w.baseline > 0.0 { format!(", from {} on {}", price(w.baseline), w.baseline_date) } else { String::new() };
        let body = format!("{} ({}) is now {now}{was}.", w.card.name, w.finish);
        if let Err(e) = app.notification().builder().title("Price alert").body(body).show() {
            tracing::warn!(error = %e, "could not post the price alert");
        }
    })
}

/// The desktop app's folder picker, opening the data folder and restart (for Settings →
/// Data), and the Save dialog for exports.
#[cfg(desktop)]
fn desktop_hooks(api: Api, app: tauri::AppHandle) -> Api {
    use tauri_plugin_dialog::DialogExt;
    use tauri_plugin_opener::OpenerExt;
    let picker = app.clone();
    let opener = app.clone();
    let saver = app.clone();
    api.with_folder_picker(Arc::new(move || {
        let chosen = picker.dialog().file().set_title("Choose a folder for your collection").blocking_pick_folder()?;
        chosen.into_path().ok()
    }))
    .with_folder_opener(Arc::new(move |path| {
        opener.opener().open_path(path.to_string_lossy(), None::<&str>).map_err(|e| anyhow::anyhow!("{e}"))
    }))
    .with_save_chooser(Arc::new(move |dir, name| {
        let ext = std::path::Path::new(name).extension().and_then(|e| e.to_str()).unwrap_or("").to_string();
        let kind = match ext.as_str() {
            "csv" => "CSV",
            "html" => "Web page",
            _ => "TCG Binder collection",
        };
        saver
            .dialog()
            .file()
            .set_title("Save the export")
            .set_directory(dir)
            .set_file_name(name)
            .add_filter(kind, &[&ext])
            .blocking_save_file()?
            .into_path()
            .ok()
    }))
    .with_restart(Arc::new(move || app.restart()))
}

/// The iPhone app's entry point.
#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn mobile_main() {
    run(Options::default());
}
