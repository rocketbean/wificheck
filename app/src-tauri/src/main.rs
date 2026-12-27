// Windows would open a console window next to the app without this
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod network;
mod panel;
mod script;
mod update;

use network::Network;
use panel::Icon;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::net::Ipv4Addr;
use std::path::PathBuf;
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_notification::NotificationExt;
use tauri_plugin_opener::OpenerExt;

const LOOK_EVERY: Duration = Duration::from_secs(5);
const RETRY_AFTER: Duration = Duration::from_secs(60);
const RETRIES: u32 = 5;

/// The only pages the About section can open.
const LINKS: [(&str, &str); 4] = [
    ("github", "https://github.com/rocketbean"),
    ("linkedin", "https://www.linkedin.com/in/castmonkeys/"),
    ("source", "https://github.com/rocketbean/wificheck"),
    ("downloads", "https://github.com/rocketbean/wificheck-downloads/releases/latest"),
];

#[derive(Clone, Deserialize, Serialize)]
#[serde(default)]
struct Settings {
    auto: bool,
    updates: bool,
    /// When it last looked for an update, in seconds
    updates_checked: u64,
    /// The versions the user was told about, and doesn't want
    notified: String,
    skipped: String,
}

impl Default for Settings {
    fn default() -> Self {
        Settings { auto: false, updates: true, updates_checked: 0, notified: String::new(), skipped: String::new() }
    }
}

/// Translated text that the panel sends once it has loaded.
#[derive(Clone, Default, Deserialize)]
struct Texts {
    language: String,
    open: String,
    check: String,
    quit: String,
    danger_title: String,
    danger_body: String,
    caution_title: String,
    update_title: String,
}

#[derive(Default)]
struct Check {
    running: bool,
    result: Option<Value>,
    checked_at: u64,
    problem: String,
    /// Goes up when the network changes, so a check of the previous one is thrown away
    network_number: u32,
}

#[derive(Default)]
struct App {
    check: Mutex<Check>,
    settings: Mutex<Settings>,
    texts: Mutex<Texts>,
    hidden_at: Mutex<Option<Instant>>,
}

fn settings_file(app: &AppHandle) -> Option<PathBuf> {
    Some(app.path().app_config_dir().ok()?.join("settings.json"))
}

/// Keeps the change only if it could be saved.
fn change_settings(app: &AppHandle, change: impl FnOnce(&mut Settings)) -> Result<(), String> {
    let app_state = app.state::<App>();
    let mut settings = app_state.settings.lock().unwrap();
    let mut changed = settings.clone();
    change(&mut changed);
    let file = settings_file(app).ok_or("no settings folder")?;
    if let Some(folder) = file.parent() {
        std::fs::create_dir_all(folder).map_err(|error| error.to_string())?;
    }
    std::fs::write(file, json!(changed).to_string()).map_err(|error| error.to_string())?;
    *settings = changed;
    Ok(())
}

fn state(app: &AppHandle) -> Value {
    let app_state = app.state::<App>();
    let check = app_state.check.lock().unwrap();
    let settings = app_state.settings.lock().unwrap();
    json!({
        "checking": check.running,
        "result": check.result,
        "checkedAt": check.checked_at,
        "problem": check.problem,
        "settings": *settings,
        "openAtLogin": app.autolaunch().is_enabled().unwrap_or(false),
        "update": update::state(app),
        "canOpenWifiSettings": cfg!(any(windows, target_os = "macos")),
    })
}

fn send_state(app: &AppHandle) {
    let _ = app.emit_to("main", "state", state(app));
}

/// Starts a check unless one is running. An automatic one can send a notification.
fn start_check(app: &AppHandle, automatic: bool) {
    let network_number = {
        let app_state = app.state::<App>();
        let mut check = app_state.check.lock().unwrap();
        if check.running {
            return;
        }
        check.running = true;
        check.problem.clear();
        check.network_number
    };
    send_state(app);

    let app = app.clone();
    thread::spawn(move || {
        let language = app.state::<App>().texts.lock().unwrap().language.clone();
        let outcome = script::check(&app, &language);
        let mut finished = None;
        {
            let app_state = app.state::<App>();
            let mut check = app_state.check.lock().unwrap();
            check.running = false;
            // A result for the network we just left would be misleading
            if check.network_number == network_number {
                check.checked_at = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_millis() as u64);
                match outcome {
                    Ok(result) => {
                        finished = Some(result.clone());
                        check.result = Some(result);
                    }
                    Err(problem) => {
                        check.result = None;
                        check.problem = problem;
                    }
                }
            }
        }
        let name = finished.as_ref().and_then(|result| result["result"].as_str()).unwrap_or_default();
        panel::set_icon(&app, Icon::for_result(name));
        send_state(&app);
        if let (true, Some(result)) = (automatic, &finished) {
            notify(&app, result);
        }
    });
}

/// What an automatic check should tell the user about: signs of tampering always,
/// and unusual items unless they were marked safe or ignored.
fn notification(result: &Value, texts: &Texts) -> Option<(String, String)> {
    if result["result"] == "danger" {
        return Some((texts.danger_title.clone(), texts.danger_body.clone()));
    }
    if result["result"] != "caution" {
        return None;
    }
    let items: Vec<String> = result["checks"]
        .as_array()?
        .iter()
        .filter(|check| check["status"] == "caution" && check["tag"] == "")
        .map(|check| format!("{}: {}", check["label"].as_str().unwrap_or_default(), check["text"].as_str().unwrap_or_default()))
        .collect();
    (!items.is_empty()).then(|| (texts.caution_title.clone(), items.join("\n")))
}

fn notify(app: &AppHandle, result: &Value) {
    let texts = app.state::<App>().texts.lock().unwrap().clone();
    if let Some((title, body)) = notification(result, &texts) {
        let _ = app.notification().builder().title(title).body(body).show();
    }
}

/// Clears the result when the network changes, and checks the new one if that's turned on.
fn watch(app: AppHandle) {
    let mut last = Network::current();
    let mut last_look = SystemTime::now();
    let mut waiting = true;
    let mut steady = true;
    let mut retries = 0;
    let mut last_check = Instant::now();
    loop {
        thread::sleep(LOOK_EVERY);
        // The clock jumps ahead when the computer wakes from sleep
        let woke = last_look.elapsed().is_ok_and(|time| time > LOOK_EVERY * 6);
        last_look = SystemTime::now();

        let now = Network::current().map(|network| network.remember(last.as_ref()));
        let changed = match (&last, &now) {
            (Some(before), Some(after)) => !before.same_as(after),
            (None, None) => false,
            _ => true,
        };
        if changed {
            let app_state = app.state::<App>();
            let mut check = app_state.check.lock().unwrap();
            check.network_number += 1;
            check.result = None;
            check.problem.clear();
            drop(check);
            panel::set_icon(&app, Icon::Idle);
            send_state(&app);
        }
        if changed || woke {
            waiting = true;
            retries = 0;
        }
        last = now;
        let settled = steady && !changed;
        steady = !changed;

        let (auto, running, unfinished) = {
            let app_state = app.state::<App>();
            let auto = app_state.settings.lock().unwrap().auto;
            let check = app_state.check.lock().unwrap();
            let reason = check.result.as_ref().and_then(|result| result["reason"].as_str()).unwrap_or_default();
            (auto, check.running, matches!(reason, "login" | "offline"))
        };
        if !auto || running || last.is_none() {
            // Turning automatic checks on later starts with a check
            waiting |= !auto;
            continue;
        }
        let retry = unfinished && retries < RETRIES && last_check.elapsed() > RETRY_AFTER;
        if (waiting && settled) || retry {
            retries += u32::from(!waiting);
            waiting = false;
            last_check = Instant::now();
            start_check(&app, true);
        }
    }
}

#[tauri::command]
fn get_state(app: AppHandle) -> Value {
    state(&app)
}

#[tauri::command]
fn ready(app: AppHandle, texts: Texts, state: State<App>) -> Result<(), String> {
    panel::translate_menu(&app, &texts.open, &texts.check, &texts.quit).map_err(|error| error.to_string())?;
    *state.texts.lock().unwrap() = texts;
    Ok(())
}

#[tauri::command]
fn check_now(app: AppHandle) {
    start_check(&app, false);
}

/// `tag` is safe, ignored, or empty to remove the mark.
#[tauri::command(async)]
fn mark(app: AppHandle, id: String, tag: String) -> Result<(), String> {
    let action = match tag.as_str() {
        "safe" => "--safe",
        "ignored" => "--ignore",
        "" => "--unmark",
        _ => return Err("unknown mark".into()),
    };
    let language = app.state::<App>().texts.lock().unwrap().language.clone();
    let (code, text) = script::run(&app, &[action, &id], &language)?;
    if code != 0 {
        return Err(text.trim().to_string());
    }
    if tag.is_empty() {
        // Only a new check can offer the item for marking again
        start_check(&app, false);
        return Ok(());
    }
    {
        let app_state = app.state::<App>();
        let mut check = app_state.check.lock().unwrap();
        if let Some(checks) = check.result.as_mut().and_then(|result| result["checks"].as_array_mut()) {
            for item in checks.iter_mut().filter(|item| item["id"] == id.as_str()) {
                item["tag"] = json!(tag);
            }
        }
    }
    send_state(&app);
    Ok(())
}

#[tauri::command]
fn set_auto(app: AppHandle, on: bool) -> Result<(), String> {
    change_settings(&app, |settings| settings.auto = on)?;
    send_state(&app);
    Ok(())
}

#[tauri::command]
fn set_updates(app: AppHandle, on: bool) -> Result<(), String> {
    change_settings(&app, |settings| settings.updates = on)?;
    send_state(&app);
    Ok(())
}

#[tauri::command]
fn set_open_at_login(app: AppHandle, on: bool) -> Result<(), String> {
    let autostart = app.autolaunch();
    if on { autostart.enable() } else { autostart.disable() }.map_err(|error| error.to_string())?;
    send_state(&app);
    Ok(())
}

#[tauri::command]
fn open_link(app: AppHandle, name: String) -> Result<(), String> {
    let (_, address) = LINKS.iter().find(|(link, _)| *link == name).ok_or("unknown link")?;
    app.opener().open_url(*address, None::<&str>).map_err(|error| error.to_string())
}

/// Opens the public registry's page about an address. The app itself never contacts it.
#[tauri::command]
fn look_up(app: AppHandle, address: Ipv4Addr) -> Result<(), String> {
    let page = format!("https://search.arin.net/rdap/?query={address}");
    app.opener().open_url(page, None::<&str>).map_err(|error| error.to_string())
}

#[tauri::command]
fn open_wifi_settings(app: AppHandle) -> Result<(), String> {
    let page = if cfg!(windows) { "ms-settings:network-wifi" } else { "x-apple.systempreferences:com.apple.wifi-settings-extension" };
    app.opener().open_url(page, None::<&str>).map_err(|error| error.to_string())
}

#[tauri::command]
fn quit(app: AppHandle) {
    app.exit(0);
}

fn main() {
    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| panel::show(app, None)))
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_autostart::Builder::new().arg("--hidden").build())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(App::default())
        .manage(update::Updates::default())
        .invoke_handler(tauri::generate_handler![
            get_state, ready, check_now, mark, set_auto, set_updates, set_open_at_login, open_link, look_up, open_wifi_settings, quit,
            update::look_for_update, update::put_off_update, update::install_update
        ])
        .on_window_event(|window, event| match event {
            WindowEvent::Focused(false) => panel::hide(window.app_handle()),
            WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                panel::hide(window.app_handle());
            }
            _ => {}
        })
        .setup(|app| {
            let handle = app.handle().clone();
            if let Some(text) = settings_file(&handle).and_then(|file| std::fs::read_to_string(file).ok()) {
                *app.state::<App>().settings.lock().unwrap() = serde_json::from_str(&text).unwrap_or_default();
            }
            #[cfg(target_os = "macos")]
            panel::follow_full_screen(&handle)?;
            panel::create_tray(&handle)?;
            // Someone who opened it by hand should see that it's running
            if !std::env::args().any(|argument| argument == "--hidden") {
                let handle = handle.clone();
                thread::spawn(move || {
                    // The icon has no place in the menu bar or taskbar yet, and the panel opens next to it
                    thread::sleep(Duration::from_millis(500));
                    panel::show(&handle, None);
                });
            }
            let for_updates = handle.clone();
            thread::spawn(move || update::watch(for_updates));
            thread::spawn(move || watch(handle));
            Ok(())
        })
        .build(tauri::generate_context!());
    #[cfg_attr(not(target_os = "macos"), allow(unused_mut))]
    let mut app = builder.expect("WifiCheck couldn't start");
    // No Dock icon. Set before the panel exists, or it can't open over a full-screen app
    #[cfg(target_os = "macos")]
    app.set_activation_policy(tauri::ActivationPolicy::Accessory);
    app.run(|_app, _event| {
        // Opening the app again in Finder doesn't start a second copy
        #[cfg(target_os = "macos")]
        if let tauri::RunEvent::Reopen { .. } = _event {
            panel::show(_app, None);
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn result(name: &str, tag: &str) -> Value {
        json!({ "result": name, "checks": [
            { "status": "caution", "label": "Router", "text": "shares its address", "tag": tag },
            { "status": "ok", "label": "Websites", "text": "real", "tag": "" },
        ]})
    }
    fn texts() -> Texts {
        Texts { danger_title: "Danger".into(), caution_title: "Careful".into(), ..Texts::default() }
    }

    #[test]
    fn older_settings_files_still_work() {
        let settings: Settings = serde_json::from_str(r#"{"auto":true}"#).unwrap();
        assert!(settings.auto && settings.updates);
    }

    #[test]
    fn an_unmarked_item_is_announced() {
        let (title, body) = notification(&result("caution", ""), &texts()).unwrap();
        assert_eq!((title.as_str(), body.as_str()), ("Careful", "Router: shares its address"));
    }

    #[test]
    fn marked_items_are_silent() {
        assert!(notification(&result("caution", "safe"), &texts()).is_none());
        assert!(notification(&result("caution", "ignored"), &texts()).is_none());
    }

    #[test]
    fn tampering_is_announced_whatever_was_marked() {
        assert_eq!(notification(&result("danger", "ignored"), &texts()).unwrap().0, "Danger");
    }

    #[test]
    fn a_good_result_is_silent() {
        assert!(notification(&result("ok", ""), &texts()).is_none());
    }
}
