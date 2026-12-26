//! Runs the check script, the same one the terminal version uses.
use serde_json::Value;
use std::io::Read;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};
use tauri::{path::BaseDirectory, AppHandle, Manager};

const TIME_LIMIT: Duration = Duration::from_secs(240);

fn command(app: &AppHandle, args: &[&str], language: &str) -> Result<Command, String> {
    let script = app
        .path()
        .resolve("wificheck.cmd", BaseDirectory::Resource)
        .map_err(|error| error.to_string())?;

    #[cfg(windows)]
    let mut command = {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        // The same line as in src/launcher.cmd, without the console window that cmd would open
        const RUN: &str = "if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { exit 4 }; \
            $t=[IO.File]::ReadAllText($env:WIFICHECK_FILE); $a=$t.IndexOf('#== WINDOWS '+'START'); \
            $b=$t.IndexOf('#== WINDOWS '+'END'); & ([ScriptBlock]::Create($t.Substring($a,$b-$a)))";
        let mut command = Command::new("powershell.exe");
        command
            .args(["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", RUN])
            // Tauri can return a \\?\ path, which PowerShell 5.1 doesn't always accept
            .env("WIFICHECK_FILE", script.to_string_lossy().trim_start_matches(r"\\?\"))
            .env("WIFICHECK_DNS", args.join(" "))
            .creation_flags(CREATE_NO_WINDOW);
        command
    };
    #[cfg(not(windows))]
    let mut command = {
        let mut command = Command::new("bash");
        command.arg(script).args(args);
        // An AppImage brings its own libraries, and the system's curl and dig can fail with them
        #[cfg(target_os = "linux")]
        if std::env::var_os("APPIMAGE").is_some() || std::env::var_os("APPDIR").is_some() {
            command.env_remove("LD_LIBRARY_PATH").env_remove("LD_PRELOAD");
        }
        command
    };

    command
        .env("WIFICHECK_LANG", language)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    Ok(command)
}

/// Returns the exit code and what the script printed.
pub fn run(app: &AppHandle, args: &[&str], language: &str) -> Result<(i32, String), String> {
    let mut child = command(app, args, language)?.spawn().map_err(|error| error.to_string())?;
    let mut stdout = child.stdout.take().ok_or("no output")?;
    let reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        let _ = stdout.read_to_end(&mut bytes);
        String::from_utf8_lossy(&bytes).into_owned()
    });

    let started = Instant::now();
    let status = loop {
        if let Some(status) = child.try_wait().map_err(|error| error.to_string())? {
            break status;
        }
        if started.elapsed() > TIME_LIMIT {
            let _ = child.kill();
            let _ = child.wait();
            return Err("the check took too long".into());
        }
        thread::sleep(Duration::from_millis(100));
    };
    let text = reader.join().map_err(|_| "couldn't read the output")?;
    Ok((status.code().unwrap_or(-1), text))
}

pub fn check(app: &AppHandle, language: &str) -> Result<Value, String> {
    let (code, text) = run(app, &["--json"], language)?;
    serde_json::from_str(text.trim()).map_err(|_| format!("the check stopped early (code {code})"))
}
