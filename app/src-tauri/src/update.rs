//! Looks for a new version once a day, and installs it only when the user asks.
use crate::{change_settings, send_state, App};
use serde_json::{json, Value};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tauri::{async_runtime, AppHandle, Manager};
use tauri_plugin_notification::NotificationExt;
use tauri_plugin_updater::{Update, UpdaterExt};

const DAY: u64 = 24 * 60 * 60;
const FIRST_LOOK: Duration = Duration::from_secs(60);
const LOOK_EVERY: Duration = Duration::from_secs(60 * 60);
/// Enough for the notes of any release. The file comes from the internet, so it has a limit
const NOTES_LIMIT: usize = 4000;
const NOTICE_LIMIT: usize = 160;

#[derive(Default)]
pub struct Updates(Mutex<Status>);

#[derive(Default)]
struct Status {
    found: Option<Update>,
    /// looking, latest, downloading, failed, or empty
    step: &'static str,
    percent: u64,
}

/// A build without the public key can't check an update's signature, so it doesn't look for any.
pub fn supported(app: &AppHandle) -> bool {
    app.config().plugins.0.get("updater").and_then(|updater| updater["pubkey"].as_str()).is_some_and(|key| !key.is_empty())
}

/// Only the AppImage can replace itself on Linux. On Mac, an app that runs from the disk image, or
/// from the read-only copy macOS makes of a new download, can't either.
fn can_install() -> bool {
    if cfg!(target_os = "linux") {
        return std::env::var_os("APPIMAGE").is_some();
    }
    let path = std::env::current_exe().unwrap_or_default();
    let path = path.to_string_lossy();
    !(cfg!(target_os = "macos") && (path.starts_with("/Volumes/") || path.contains("/AppTranslocation/")))
}

pub fn state(app: &AppHandle) -> Value {
    let updates = app.state::<Updates>();
    let status = updates.0.lock().unwrap();
    json!({
        "supported": supported(app),
        "step": status.step,
        "percent": status.percent,
        "version": status.found.as_ref().map(|update| &update.version),
        "notes": status.found.as_ref().map(|update| shorten(&plain(update.body.as_deref().unwrap_or_default()), NOTES_LIMIT)),
        "canInstall": can_install(),
    })
}

fn set_step(app: &AppHandle, step: &'static str) {
    app.state::<Updates>().0.lock().unwrap().step = step;
    send_state(app);
}

/// Release notes are Markdown, and the panel and notifications show plain text.
fn plain(notes: &str) -> String {
    let lines: Vec<String> = notes
        .lines()
        .map(|line| {
            let line = line.trim_end().trim_start_matches('#').replace(['`', '*'], "");
            match line.strip_prefix("- ") {
                Some(item) => format!("• {item}"),
                None => line.trim_start().to_string(),
            }
        })
        .collect();
    lines.join("\n").trim().to_string()
}

fn shorten(text: &str, limit: usize) -> String {
    if text.chars().count() <= limit {
        return text.to_string();
    }
    text.chars().take(limit - 1).chain(['…']).collect()
}

fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_secs())
}

/// Also due when the last look is in the future, which happens after the clock was wrong.
fn due(last: u64, now: u64) -> bool {
    now < last || now - last >= DAY
}

/// `by_hand` also offers a version that was skipped before.
fn look(app: &AppHandle, by_hand: bool) {
    {
        let updates = app.state::<Updates>();
        let mut status = updates.0.lock().unwrap();
        if matches!(status.step, "looking" | "downloading") {
            return;
        }
        status.step = "looking";
    }
    send_state(app);

    let answer = async_runtime::block_on(async { app.updater()?.check().await });
    let Ok(found) = answer else {
        // An automatic look tries again in an hour, and nobody needs to hear about it
        set_step(app, if by_hand { "failed" } else { "" });
        return;
    };
    let mut announce = None;
    let _ = change_settings(app, |settings| {
        settings.updates_checked = now();
        if let Some(update) = &found {
            if !by_hand && settings.notified != update.version && settings.skipped != update.version {
                settings.notified = update.version.clone();
                announce = Some(update.clone());
            }
        }
    });
    let skipped = app.state::<App>().settings.lock().unwrap().skipped.clone();
    {
        let updates = app.state::<Updates>();
        let mut status = updates.0.lock().unwrap();
        status.found = found.filter(|update| by_hand || update.version != skipped);
        status.step = if status.found.is_none() { "latest" } else { "" };
    }
    send_state(app);
    if let Some(update) = announce {
        let title = app.state::<App>().texts.lock().unwrap().update_title.replace("{version}", &update.version);
        let notes = plain(update.body.as_deref().unwrap_or_default());
        let _ = app.notification().builder().title(title).body(shorten(&notes, NOTICE_LIMIT)).show();
    }
}

pub fn watch(app: AppHandle) {
    if !supported(&app) {
        return;
    }
    thread::sleep(FIRST_LOOK);
    loop {
        let wanted = {
            let app_state = app.state::<App>();
            let settings = app_state.settings.lock().unwrap();
            settings.updates && due(settings.updates_checked, now())
        };
        if wanted && !unsafe_network(&app) {
            look(&app, false);
        }
        thread::sleep(LOOK_EVERY);
    }
}

fn unsafe_network(app: &AppHandle) -> bool {
    app.state::<App>().check.lock().unwrap().result.as_ref().is_some_and(|result| result["result"] == "danger")
}

// The commands use their own threads, because block_on can't run on the ones Tauri uses for commands
#[tauri::command]
pub fn look_for_update(app: AppHandle) {
    if supported(&app) {
        thread::spawn(move || look(&app, true));
    }
}

/// `skip` hides this version for good. Otherwise it's offered again after the next daily look.
#[tauri::command]
pub fn put_off_update(app: AppHandle, skip: bool) -> Result<(), String> {
    let found = {
        let updates = app.state::<Updates>();
        let mut status = updates.0.lock().unwrap();
        if status.step == "downloading" {
            return Ok(());
        }
        status.step = "";
        status.found.take()
    };
    if let (true, Some(update)) = (skip, found) {
        change_settings(&app, |settings| settings.skipped = update.version)?;
    }
    send_state(&app);
    Ok(())
}

/// Downloads the update, checks its signature, installs it and starts the new version.
#[tauri::command]
pub fn install_update(app: AppHandle) {
    thread::spawn(move || install(&app));
}

fn install(app: &AppHandle) {
    let update = {
        let updates = app.state::<Updates>();
        let mut status = updates.0.lock().unwrap();
        let Some(update) = status.found.clone().filter(|_| can_install() && status.step != "downloading") else { return };
        status.step = "downloading";
        status.percent = 0;
        update
    };
    send_state(app);

    let mut received = 0;
    let progress = app.clone();
    let outcome = async_runtime::block_on(update.download_and_install(
        move |size, total| {
            received += size as u64;
            let percent = total.filter(|total| *total > 0).map_or(0, |total| (received * 100 / total).min(100));
            let updates = progress.state::<Updates>();
            let mut status = updates.0.lock().unwrap();
            if status.percent != percent {
                status.percent = percent;
                drop(status);
                send_state(&progress);
            }
        },
        || {},
    ));
    match outcome {
        Ok(()) => app.restart(),
        Err(_) => set_step(app, "failed"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn looks_once_a_day() {
        assert!(due(0, 1_800_000_000));
        assert!(!due(1_800_000_000, 1_800_000_000 + DAY - 1));
        assert!(due(1_800_000_000, 1_800_000_000 + DAY));
    }

    #[test]
    fn a_clock_that_was_wrong_does_not_stop_it() {
        assert!(due(1_900_000_000, 1_800_000_000));
    }

    #[test]
    fn notes_become_plain_text() {
        assert_eq!(plain("### Added\n\n- A `--fast` option\n- **New** icon\n"), "Added\n\n• A --fast option\n• New icon");
    }

    #[test]
    fn long_notes_are_cut_between_characters() {
        assert_eq!(shorten("ééééé", 3), "éé…");
        assert_eq!(shorten("ééé", 3), "ééé");
    }
}
