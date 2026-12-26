//! The tray icon and the panel that opens from it.
use crate::{start_check, App};
use std::time::{Duration, Instant};
use tauri::{
    image::Image,
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, LogicalSize, Manager, PhysicalPosition, Rect,
};

const GAP: i32 = 6;
/// The same as in tauri.conf.json. Linux gives a hidden window's size as 1 by 1, so it can't be asked
const SIZE: LogicalSize<f64> = LogicalSize { width: 348.0, height: 560.0 };

pub enum Icon {
    Idle,
    Ok,
    Caution,
    Danger,
}

impl Icon {
    pub fn for_result(result: &str) -> Icon {
        match result {
            "ok" => Icon::Ok,
            "danger" => Icon::Danger,
            "caution" | "partly" => Icon::Caution,
            _ => Icon::Idle,
        }
    }
    fn image(&self) -> tauri::Result<Image<'static>> {
        Image::from_bytes(match self {
            Icon::Idle => include_bytes!("../icons/tray/idle.png"),
            Icon::Ok => include_bytes!("../icons/tray/ok.png"),
            Icon::Caution => include_bytes!("../icons/tray/caution.png"),
            Icon::Danger => include_bytes!("../icons/tray/danger.png"),
        })
    }
}

fn menu(app: &AppHandle, open: &str, check: &str, quit: &str) -> tauri::Result<Menu<tauri::Wry>> {
    Menu::with_items(
        app,
        &[
            &MenuItem::with_id(app, "open", open, true, None::<&str>)?,
            &MenuItem::with_id(app, "check", check, true, None::<&str>)?,
            &MenuItem::with_id(app, "quit", quit, true, None::<&str>)?,
        ],
    )
}

/// The panel sends translated text once it has loaded.
pub fn translate_menu(app: &AppHandle, open: &str, check: &str, quit: &str) -> tauri::Result<()> {
    if let Some(tray) = app.tray_by_id("main") {
        tray.set_menu(Some(menu(app, open, check, quit)?))?;
    }
    Ok(())
}

pub fn create_tray(app: &AppHandle) -> tauri::Result<()> {
    TrayIconBuilder::with_id("main")
        // On Mac, a template icon follows the menu bar's color. The colored ones must not
        .icon_templated(Icon::Idle.image()?)
        .tooltip("WifiCheck")
        .menu(&menu(app, "Open", "Check now", "Quit")?)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id.as_ref() {
            "open" => show(app, None),
            "check" => {
                show(app, None);
                start_check(app, false);
            }
            "quit" => app.exit(0),
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            // Linux doesn't report clicks, so people open the panel from the menu there
            if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, rect, .. } = event {
                toggle(tray.app_handle(), rect);
            }
        })
        .build(app)?;
    Ok(())
}

pub fn set_icon(app: &AppHandle, icon: Icon) {
    if let Some(tray) = app.tray_by_id("main") {
        if let Ok(image) = icon.image() {
            let _ = match icon {
                Icon::Idle => tray.set_icon_templated(Some(image)),
                _ => tray.set_icon(Some(image)),
            };
        }
    }
}

/// Lets the panel open over a full-screen app. Otherwise it opens on the desktop behind it.
#[cfg(target_os = "macos")]
pub fn follow_full_screen(app: &AppHandle) -> tauri::Result<()> {
    use objc2_app_kit::{NSStatusWindowLevel, NSWindow, NSWindowCollectionBehavior as Behavior};
    if let Some(window) = app.get_webview_window("main") {
        // SAFETY: setup runs on the main thread, and the window lives as long as the app
        let ns_window = unsafe { &*window.ns_window()?.cast::<NSWindow>() };
        ns_window.setCollectionBehavior(Behavior::CanJoinAllSpaces | Behavior::FullScreenAuxiliary);
        ns_window.setLevel(NSStatusWindowLevel);
    }
    Ok(())
}

fn toggle(app: &AppHandle, tray: Rect) {
    let Some(window) = app.get_webview_window("main") else { return };
    // Clicking the icon while the panel is open first hides it by taking the focus away
    let just_hidden = app.state::<App>().hidden_at.lock().unwrap().is_some_and(|at: Instant| at.elapsed() < Duration::from_millis(300));
    if window.is_visible().unwrap_or(false) {
        hide(app);
    } else if !just_hidden {
        show(app, Some(tray));
    }
}

pub fn hide(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        if window.is_visible().unwrap_or(false) {
            let _ = window.hide();
            *app.state::<App>().hidden_at.lock().unwrap() = Some(Instant::now());
        }
    }
}

pub fn show(app: &AppHandle, tray: Option<Rect>) {
    let Some(window) = app.get_webview_window("main") else { return };
    let tray = tray.or_else(|| app.tray_by_id("main").and_then(|tray| tray.rect().ok().flatten()));
    if let Some(position) = place(app, tray) {
        let _ = window.set_position(position);
    }
    let _ = window.show();
    #[cfg(target_os = "macos")]
    bring_forward(app, &window);
    let _ = window.set_focus();
}

/// macOS keeps the windows of an app that isn't active behind the others.
#[cfg(target_os = "macos")]
fn bring_forward(app: &AppHandle, window: &tauri::WebviewWindow) {
    let window = window.clone();
    let _ = app.run_on_main_thread(move || {
        if let Ok(ns_window) = window.ns_window() {
            // SAFETY: this runs on the main thread, and the window lives as long as the app
            unsafe { &*ns_window.cast::<objc2_app_kit::NSWindow>() }.orderFrontRegardless();
        }
    });
}

/// Below the icon when it's at the top of the screen, above it when it's at the bottom.
fn place(app: &AppHandle, tray: Option<Rect>) -> Option<PhysicalPosition<i32>> {
    let window = app.get_webview_window("main")?;
    let icon = tray.map(|rect| {
        let scale = window.scale_factor().unwrap_or(1.0);
        (rect.position.to_physical::<i32>(scale), rect.size.to_physical::<i32>(scale))
    });
    let monitor = icon
        .and_then(|(position, _)| app.monitor_from_point(position.x.into(), position.y.into()).ok().flatten())
        .or_else(|| app.primary_monitor().ok().flatten())?;
    let panel = SIZE.to_physical::<i32>(monitor.scale_factor());
    let area = monitor.work_area();
    let (left, top) = (area.position.x + GAP, area.position.y + GAP);
    let right = area.position.x + area.size.width as i32 - panel.width - GAP;
    let bottom = area.position.y + area.size.height as i32 - panel.height - GAP;

    let Some((position, size)) = icon else {
        return Some(PhysicalPosition::new(right, top));
    };
    let x = position.x + size.width / 2 - panel.width / 2;
    let icon_is_low = position.y > area.position.y + area.size.height as i32 / 2;
    let y = if icon_is_low { bottom } else { top };
    Some(PhysicalPosition::new(x.clamp(left, right.max(left)), y))
}
