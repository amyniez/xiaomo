// 小墨 · 桌面宠物
// Tauri v2 + 原生 Webview，不依赖 Node/前端构建工具，ui/ 目录直接打包。
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

use device_query::{DeviceState, Keycode};
use serde::{Deserialize, Serialize};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, LogicalSize, Manager, PhysicalPosition, PhysicalSize, WebviewUrl,
    WebviewWindow, WebviewWindowBuilder, WindowEvent,
};

/// 基准窗口尺寸（缩放 100% 时），与 assets 里 1400x1250 的画布比例一致。
const MAIN_W: f64 = 336.0;
const MAIN_H: f64 = 300.0;
const EDGE_MARGIN: i32 = 48;

#[derive(Clone, Serialize, Deserialize)]
#[serde(default)]
struct Settings {
    scale: f64,
    always_on_top: bool,
    autostart: bool,
    keycap: bool,
    typing_react: bool,
    mouse_follow: bool,
    x: Option<i32>,
    y: Option<i32>,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            scale: 1.0,
            always_on_top: true,
            autostart: false,
            keycap: true,
            typing_react: true,
            mouse_follow: true,
            x: None,
            y: None,
        }
    }
}

struct AppState {
    settings: Mutex<Settings>,
    paused: AtomicBool,
    click_through: AtomicBool,
    last_save: Mutex<Instant>,
}

#[derive(Clone, Serialize)]
struct KeyEvent {
    label: String,
    code: String,
}

#[derive(Clone, Serialize)]
struct MouseEvent {
    nx: f64,
    ny: f64,
}

/* ---------------------------------- 配置 ---------------------------------- */

fn config_file(app: &AppHandle) -> Option<PathBuf> {
    app.path().app_config_dir().ok().map(|d| d.join("settings.json"))
}

fn load_settings(app: &AppHandle) -> Settings {
    config_file(app)
        .and_then(|p| std::fs::read_to_string(p).ok())
        .and_then(|t| serde_json::from_str::<Settings>(&t).ok())
        .unwrap_or_default()
}

fn persist(app: &AppHandle, settings: &Settings) {
    if let Some(path) = config_file(app) {
        if let Some(dir) = path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        if let Ok(text) = serde_json::to_string_pretty(settings) {
            let _ = std::fs::write(path, text);
        }
    }
}

/* ---------------------------------- 开机自启 -------------------------------- */

#[cfg(windows)]
const RUN_KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";

#[cfg(windows)]
fn autostart_enabled() -> bool {
    std::process::Command::new("reg")
        .args(["query", RUN_KEY, "/v", "MOPET"])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

#[cfg(windows)]
fn set_autostart(on: bool) {
    if on {
        let exe = match std::env::current_exe() {
            Ok(p) => p,
            Err(_) => return,
        };
        let cmd = format!("\"{}\"", exe.display());
        let _ = std::process::Command::new("reg")
            .args([
                "add", RUN_KEY, "/v", "MOPET", "/t", "REG_SZ", "/d", cmd.as_str(), "/f",
            ])
            .output();
    } else {
        let _ = std::process::Command::new("reg")
            .args(["delete", RUN_KEY, "/v", "MOPET", "/f"])
            .output();
    }
}

#[cfg(not(windows))]
fn autostart_enabled() -> bool {
    false
}

#[cfg(not(windows))]
fn set_autostart(_on: bool) {}

/* ---------------------------------- 窗口 ---------------------------------- */

fn build_main(app: &AppHandle, settings: &Settings) -> tauri::Result<()> {
    if app.get_webview_window("main").is_some() {
        return Ok(());
    }

    let win = WebviewWindowBuilder::new(app, "main", WebviewUrl::App("index.html".into()))
        .title("MOPET")
        .inner_size(MAIN_W * settings.scale, MAIN_H * settings.scale)
        .resizable(false)
        .maximizable(false)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(settings.always_on_top)
        .skip_taskbar(true)
        .visible(false)
        .build()?;

    match (settings.x, settings.y) {
        (Some(x), Some(y)) => {
            let _ = win.set_position(PhysicalPosition::new(x, y));
        }
        _ => place_bottom_right(&win),
    }

    win.show()?;
    Ok(())
}

fn ensure_menu(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    if let Some(win) = app.get_webview_window("menu") {
        return Ok(win);
    }
    WebviewWindowBuilder::new(app, "menu", WebviewUrl::App("menu.html".into()))
        .title("menu")
        .inner_size(176.0, 258.0)
        .resizable(false)
        .maximizable(false)
        .minimizable(false)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .visible(false)
        .build()
}

fn ensure_settings(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    if let Some(win) = app.get_webview_window("settings") {
        return Ok(win);
    }
    WebviewWindowBuilder::new(app, "settings", WebviewUrl::App("settings.html".into()))
        .title("小墨 · 设置")
        .inner_size(430.0, 486.0)
        .resizable(false)
        .maximizable(false)
        .center()
        .always_on_top(true)
        .visible(false)
        .build()
}

fn place_bottom_right(win: &WebviewWindow) {
    let fallback = PhysicalSize::new((MAIN_W as u32).max(1), (MAIN_H as u32).max(1));
    let win_size = win.outer_size().unwrap_or(fallback);
    if let Ok(Some(monitor)) = win.primary_monitor() {
        let origin = monitor.position();
        let size = monitor.size();
        let x = origin.x + size.width as i32 - win_size.width as i32 - EDGE_MARGIN;
        let y = origin.y + size.height as i32 - win_size.height as i32 - EDGE_MARGIN;
        let _ = win.set_position(PhysicalPosition::new(x, y));
    }
}

fn toggle_pet(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        if win.is_visible().unwrap_or(false) {
            let _ = win.hide();
        } else {
            let _ = win.show();
            let _ = win.set_focus();
        }
    }
}

/* ---------------------------------- 托盘 ---------------------------------- */

fn build_tray(app: &AppHandle) -> tauri::Result<()> {
    let toggle = MenuItem::with_id(app, "toggle", "显示 / 隐藏小墨", true, None::<&str>)?;
    let settings = MenuItem::with_id(app, "settings", "设置…", true, None::<&str>)?;
    let pause = MenuItem::with_id(app, "pause", "暂停 / 恢复键鼠响应", true, None::<&str>)?;
    let through = MenuItem::with_id(app, "through", "开启 / 关闭鼠标穿透", true, None::<&str>)?;
    let reset = MenuItem::with_id(app, "reset", "重置位置", true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "quit", "退出", true, None::<&str>)?;

    let menu = Menu::with_items(
        app,
        &[&toggle, &settings, &pause, &through, &reset, &quit],
    )?;

    TrayIconBuilder::with_id("mopet-tray")
        .icon(app.default_window_icon().unwrap().clone())
        .tooltip("小墨 · 桌面宠物")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| handle_action(app, event.id.as_ref()))
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                toggle_pet(tray.app_handle());
            }
        })
        .build(app)?;

    Ok(())
}

/* --------------------------------- 指令 ---------------------------------- */

#[tauri::command]
fn get_settings(state: tauri::State<'_, AppState>) -> Settings {
    let mut s = state
        .settings
        .lock()
        .map(|s| s.clone())
        .unwrap_or_default();
    s.autostart = autostart_enabled();
    s
}

#[tauri::command]
fn save_settings(app: AppHandle, state: tauri::State<'_, AppState>, mut settings: Settings) {
    let mut current = match state.settings.lock() {
        Ok(guard) => guard,
        Err(_) => return,
    };

    if settings.x.is_none() {
        settings.x = current.x;
    }
    if settings.y.is_none() {
        settings.y = current.y;
    }

    settings.scale = settings.scale.clamp(0.25, 1.5);

    if settings.autostart != current.autostart {
        set_autostart(settings.autostart);
    }

    if let Some(win) = app.get_webview_window("main") {
        let _ = win.set_size(LogicalSize::new(
            MAIN_W * settings.scale,
            MAIN_H * settings.scale,
        ));
        let _ = win.set_always_on_top(settings.always_on_top);
    }

    *current = settings.clone();
    persist(&app, &settings);
    let _ = app.emit("settings:changed", settings);
}

#[tauri::command]
fn show_menu(app: AppHandle, x: i32, y: i32) {
    let win = match ensure_menu(&app) {
        Ok(win) => win,
        Err(_) => return,
    };

    let size = win
        .outer_size()
        .unwrap_or_else(|_| PhysicalSize::new(176, 258));

    let mut px = x + 6;
    let mut py = y + 6;

    if let Ok(Some(monitor)) = win.current_monitor() {
        let origin = monitor.position();
        let msize = monitor.size();
        let max_x = origin.x + msize.width as i32 - size.width as i32 - 8;
        let max_y = origin.y + msize.height as i32 - size.height as i32 - 8;
        px = px.min(max_x).max(origin.x + 8);
        py = py.min(max_y).max(origin.y + 8);
    }

    let _ = win.set_position(PhysicalPosition::new(px, py));
    let _ = win.show();
    let _ = win.set_focus();
}

#[tauri::command]
fn hide_menu(app: AppHandle) {
    if let Some(win) = app.get_webview_window("menu") {
        let _ = win.hide();
    }
}

#[tauri::command]
fn menu_action(app: AppHandle, action: String) {
    if let Some(win) = app.get_webview_window("menu") {
        let _ = win.hide();
    }
    handle_action(&app, action.as_str());
}

fn handle_action(app: &AppHandle, action: &str) {
    match action {
        "toggle" => toggle_pet(app),
        "hide" => {
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.hide();
            }
        }
        "show" => {
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.show();
                let _ = win.set_focus();
            }
        }
        "settings" => {
            if let Ok(win) = ensure_settings(app) {
                let _ = win.show();
                let _ = win.set_focus();
            }
        }
        "pause" => {
            let state = app.state::<AppState>();
            let next = !state.paused.load(Ordering::Relaxed);
            state.paused.store(next, Ordering::Relaxed);
            let _ = app.emit("pet:paused", next);
        }
        "through" => {
            let state = app.state::<AppState>();
            let next = !state.click_through.load(Ordering::Relaxed);
            state.click_through.store(next, Ordering::Relaxed);
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.set_ignore_cursor_events(next);
            }
        }
        "reset" => {
            if let Some(win) = app.get_webview_window("main") {
                place_bottom_right(&win);
            }
        }
        "quit" => app.exit(0),
        _ => {}
    }
}

/* ------------------------------- 全局键鼠监听 ------------------------------- */

fn start_input_loop(app: AppHandle) {
    thread::spawn(move || {
        let device = DeviceState::new();
        let mut previous: Vec<Keycode> = device.get_keys();
        let mut last_mouse_emit = Instant::now();

        loop {
            thread::sleep(Duration::from_millis(28));

            let paused = app.state::<AppState>().paused.load(Ordering::Relaxed);
            let keys = device.get_keys();

            if !paused {
                for key in keys.iter() {
                    if !previous.contains(key) {
                        let payload = KeyEvent {
                            label: key_label(key),
                            code: format!("{key:?}"),
                        };
                        let _ = app.emit("pet:key", payload);
                    }
                }

                if last_mouse_emit.elapsed() > Duration::from_millis(60) {
                    last_mouse_emit = Instant::now();
                    if let Some(win) = app.get_webview_window("main") {
                        if win.is_visible().unwrap_or(true) {
                            if let (Ok(pos), Ok(size)) = (win.outer_position(), win.outer_size()) {
                                let mouse = device.get_mouse();
                                let cx = pos.x as f64 + size.width as f64 / 2.0;
                                let cy = pos.y as f64 + size.height as f64 * 0.42;
                                let nx = ((mouse.coords.0 as f64 - cx) / 520.0).clamp(-1.0, 1.0);
                                let ny = ((mouse.coords.1 as f64 - cy) / 520.0).clamp(-1.0, 1.0);
                                let _ = app.emit("pet:mouse", MouseEvent { nx, ny });
                            }
                        }
                    }
                }
            }

            previous = keys;
        }
    });
}

fn key_label(key: &Keycode) -> String {
    let name = format!("{key:?}");
    if name.len() == 1 {
        return name.to_uppercase();
    }
    match name.as_str() {
        "Space" => "␣".into(),
        "Return" | "Enter" => "↵".into(),
        "Tab" => "⇥".into(),
        "Escape" => "Esc".into(),
        "Backspace" => "⌫".into(),
        "LShift" | "RShift" => "Shift".into(),
        "LCtrl" | "RCtrl" => "Ctrl".into(),
        "LAlt" | "RAlt" | "LOption" | "ROption" => "Alt".into(),
        "Up" => "↑".into(),
        "Down" => "↓".into(),
        "Left" => "←".into(),
        "Right" => "→".into(),
        "CapsLock" => "Caps".into(),
        other => match other.strip_prefix("Key") {
            Some(rest) => rest.to_string(),
            None => other.to_string(),
        },
    }
}

/* ---------------------------------- 启动 ---------------------------------- */

fn main() {
    tauri::Builder::default()
        .setup(|app| {
            let handle = app.handle().clone();
            let settings = load_settings(&handle);

            app.manage(AppState {
                settings: Mutex::new(settings.clone()),
                paused: AtomicBool::new(false),
                click_through: AtomicBool::new(false),
                last_save: Mutex::new(Instant::now()),
            });

            build_main(&handle, &settings)?;
            build_tray(&handle)?;
            start_input_loop(handle.clone());

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_settings,
            save_settings,
            show_menu,
            hide_menu,
            menu_action
        ])
        .on_window_event(|window, event| match event {
            WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                let _ = window.hide();
            }
            WindowEvent::Moved(position) => {
                if window.label() != "main" {
                    return;
                }
                let app = window.app_handle();
                let state = app.state::<AppState>();
                let snapshot = match state.settings.lock() {
                    Ok(mut settings) => {
                        settings.x = Some(position.x);
                        settings.y = Some(position.y);
                        settings.clone()
                    }
                    Err(_) => return,
                };
                let should_persist = match state.last_save.lock() {
                    Ok(mut last) => {
                        if last.elapsed() > Duration::from_millis(600) {
                            *last = Instant::now();
                            true
                        } else {
                            false
                        }
                    }
                    Err(_) => false,
                };
                if should_persist {
                    persist(app, &snapshot);
                }
            }
            WindowEvent::Focused(false) => {
                if window.label() == "menu" {
                    let _ = window.hide();
                }
            }
            _ => {}
        })
        .run(tauri::generate_context!())
        .expect("error while running mopet");
}
