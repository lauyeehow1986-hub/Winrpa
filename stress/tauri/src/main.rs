// CardioSys — Tauri 2 build of the synthetic cardiology-information-system test target.
// The page is the very same renderer the Electron build loads (../electron/renderer), embedded
// in the binary at build time and shown in the system WebView2. What that gives winrpa:
//   - A host process (cardiosys-tauri.exe) whose page lives in msedgewebview2.exe children.
//   - CDP only if someone opens the port: WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS in this
//     process's environment. The app itself never asks for a debugging port.
//   - Tauri does not copy the page title to the window title, so the bridge below does.
//   - Message boxes and Save As come from tauri-plugin-dialog (rfd): a TaskDialog and the
//     common IFileSaveDialog, both #32770 windows owned by the main window.
// All data is synthetic. This is a test target, not medical software.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::{Manager, State, WebviewUrl, WebviewWindow, WebviewWindowBuilder};
use tauri_plugin_dialog::{DialogExt, MessageDialogKind};

// window.cis, as the Electron preload exposes it, over Tauri's IPC. The page's own CSP
// (connect-src 'self') refuses Tauri's ipc:// fetch, so Tauri falls back to postMessage.
const BRIDGE: &str = r#"(() => {
  const inv = (cmd, args) => window.__TAURI_INTERNALS__.invoke(cmd, args || {});
  window.cis = {
    config: () => inv('cis_config'),
    rand: () => inv('cis_rand'),
    log: (event, extra) => inv('cis_log', { event, extra: extra || {} }),
    find: (procNo) => inv('cis_find', { procNo: String(procNo) }),
    login: (user, pass) => inv('cis_login', { user, pass }),
    message: (text, buttons) => inv('cis_message', { text, buttons: buttons || ['OK'] }),
    save: (procNo) => inv('cis_save', { procNo }),
  };
  const sync = () => inv('cis_title', { title: document.title });
  document.addEventListener('DOMContentLoaded', () => {
    sync();
    const t = document.querySelector('title');
    if (t) new MutationObserver(sync).observe(t, { childList: true, characterData: true, subtree: true });
  });
})();"#;

struct Opt {
    chaos: f64,
    seed: u32,
    fast: bool,
    data: Option<PathBuf>,
}

struct Cis {
    opt: Opt,
    procs: Vec<HashMap<String, String>>,
    rng: Mutex<u32>,
    log: PathBuf,
}

fn arg_value(args: &[String], name: &str) -> Option<String> {
    args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned()
}

fn find_data() -> Option<PathBuf> {
    let mut dir = std::env::current_exe().ok()?.parent()?.to_path_buf();
    for _ in 0..6 {
        for rel in ["data/procedures.csv", "stress/data/procedures.csv"] {
            let p = dir.join(rel);
            if p.is_file() {
                return Some(p);
            }
        }
        dir = dir.parent()?.to_path_buf();
    }
    None
}

fn load_procedures(file: &Path) -> Vec<HashMap<String, String>> {
    let text = fs::read_to_string(file).unwrap_or_default();
    let mut lines = text.lines().filter(|l| !l.is_empty());
    let head: Vec<String> = match lines.next() {
        Some(h) => h.split(',').map(str::to_string).collect(),
        None => return Vec::new(),
    };
    lines
        .map(|l| {
            let cells: Vec<&str> = l.split(',').collect();
            head.iter()
                .enumerate()
                .map(|(i, h)| (h.clone(), cells.get(i).unwrap_or(&"").to_string()))
                .collect()
        })
        .collect()
}

// mulberry32, as the Electron build uses, so a run can be replayed with --seed.
fn mulberry32(state: &mut u32) -> f64 {
    *state = state.wrapping_add(0x6d2b_79f5);
    let mut t = *state;
    t = (t ^ (t >> 15)).wrapping_mul(t | 1);
    t ^= t.wrapping_add((t ^ (t >> 7)).wrapping_mul(t | 61));
    ((t ^ (t >> 14)) as f64) / 4_294_967_296.0
}

// ISO 8601 UTC with milliseconds, as JavaScript's Date.toISOString() writes it.
fn iso_now() -> String {
    let d = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
    let ms = d.as_millis() as i64;
    let (secs, milli) = (ms.div_euclid(1000), ms.rem_euclid(1000));
    let (days, sod) = (secs.div_euclid(86_400), secs.rem_euclid(86_400));
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + if month <= 2 { 1 } else { 0 };
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}Z",
        year, month, day, sod / 3600, (sod / 60) % 60, sod % 60, milli
    )
}

impl Cis {
    fn load() -> Cis {
        let args: Vec<String> = std::env::args().collect();
        let chaos = arg_value(&args, "--chaos")
            .and_then(|v| v.parse::<f64>().ok())
            .unwrap_or(0.2)
            .clamp(0.0, 1.0);
        let now_ms = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis();
        let seed = arg_value(&args, "--seed")
            .and_then(|v| v.parse::<i64>().ok())
            .map(|v| v as u32)
            .unwrap_or((now_ms % 2_147_483_647) as u32);
        let data = arg_value(&args, "--data").map(PathBuf::from).or_else(find_data);
        let procs = data.as_deref().map(load_procedures).unwrap_or_default();
        let dir = std::env::temp_dir().join("cardiosys");
        let _ = fs::create_dir_all(&dir);
        Cis {
            opt: Opt { chaos, seed, fast: args.iter().any(|a| a == "--fast"), data },
            procs,
            rng: Mutex::new(seed),
            log: dir.join("tauri-events.jsonl"),
        }
    }

    fn event(&self, event: &str, extra: Map<String, Value>) {
        let mut rec = Map::new();
        rec.insert("ts".into(), json!(iso_now()));
        rec.insert("app".into(), json!("tauri"));
        rec.insert("event".into(), json!(event));
        rec.extend(extra);
        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&self.log) {
            let _ = writeln!(f, "{}", Value::Object(rec));
        }
    }

    fn find(&self, proc_no: &str) -> Option<&HashMap<String, String>> {
        let q = proc_no.trim().to_uppercase();
        self.procs.iter().find(|p| p.get("proc_no").map(String::as_str) == Some(q.as_str()))
    }
}

fn obj(pairs: &[(&str, Value)]) -> Map<String, Value> {
    pairs.iter().map(|(k, v)| (k.to_string(), v.clone())).collect()
}

fn pdf_escape(s: &str) -> String {
    s.chars()
        .map(|c| if (' '..='~').contains(&c) { c } else { '?' })
        .flat_map(|c| match c {
            '\\' | '(' | ')' => vec!['\\', c],
            _ => vec![c],
        })
        .collect()
}

// One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
fn make_pdf(rec: &HashMap<String, String>) -> Vec<u8> {
    let g = |k: &str| rec.get(k).cloned().unwrap_or_default();
    let lines = vec![
        "CardioSys - Cardiac Catheterisation Report".to_string(),
        "SYNTHETIC TEST DATA - NOT A REAL PATIENT".to_string(),
        String::new(),
        format!("Procedure no: {}", g("proc_no")),
        format!("Patient: {}   MRN: {}   DOB: {}   Sex: {}", g("patient_name"), g("mrn"), g("dob"), g("sex")),
        format!("Procedure: {}   Date: {}", g("procedure"), g("proc_date")),
        format!("Cardiologist: {}", g("cardiologist")),
        String::new(),
        format!("LVEF: {}%   Aortic pressure: {} mmHg", g("lvef"), g("ao_pressure")),
        format!("LVEDP: {} mmHg   Cardiac output: {} L/min", g("lv_edp"), g("cardiac_output")),
        format!("Medications: {}", g("medications").split(';').collect::<Vec<_>>().join(", ")),
        String::new(),
        if g("signed") == "Y" { "Report status: signed".to_string() } else { "Report status: DRAFT (unsigned)".to_string() },
    ];
    let body: Vec<String> = lines.iter().map(|l| format!("({}) Tj T*", pdf_escape(l))).collect();
    let content = format!("BT /F1 11 Tf 50 790 Td 16 TL\n{}\nET\n", body.join("\n"));
    let objs = [
        "<< /Type /Catalog /Pages 2 0 R >>".to_string(),
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".to_string(),
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>".to_string(),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".to_string(),
        format!("<< /Length {} >>\nstream\n{}endstream", content.len(), content),
    ];
    let mut out = String::from("%PDF-1.4\n");
    let mut offsets = Vec::new();
    for (i, o) in objs.iter().enumerate() {
        offsets.push(out.len());
        out.push_str(&format!("{} 0 obj\n{}\nendobj\n", i + 1, o));
    }
    let xref = out.len();
    out.push_str(&format!("xref\n0 {}\n0000000000 65535 f \n", objs.len() + 1));
    for o in offsets {
        out.push_str(&format!("{:010} 00000 n \n", o));
    }
    out.push_str(&format!(
        "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{}\n%%EOF\n",
        objs.len() + 1,
        xref
    ));
    out.into_bytes()
}

fn message(window: &WebviewWindow, cis: &Cis, text: &str, kind: MessageDialogKind) -> String {
    cis.event("dialog", obj(&[("text", json!(text)), ("kind", json!("native"))]));
    window.dialog().message(text).title("CardioSys").kind(kind).parent(window).blocking_show();
    cis.event("dialog_answer", obj(&[("text", json!(text)), ("answer", json!("OK"))]));
    "OK".to_string()
}

#[tauri::command]
fn cis_config(cis: State<Cis>) -> Value {
    json!({
        "fast": cis.opt.fast, "chaos": cis.opt.chaos, "dataOk": !cis.procs.is_empty(),
        "dataPath": cis.opt.data.as_ref().map(|p| p.display().to_string()), "build": "Tauri"
    })
}

#[tauri::command]
fn cis_rand(cis: State<Cis>) -> f64 {
    mulberry32(&mut cis.rng.lock().unwrap())
}

#[tauri::command]
fn cis_log(cis: State<Cis>, event: String, extra: Option<Map<String, Value>>) {
    cis.event(&event, extra.unwrap_or_default());
}

#[tauri::command]
fn cis_find(cis: State<Cis>, proc_no: String) -> Option<HashMap<String, String>> {
    cis.find(&proc_no).cloned()
}

#[tauri::command]
fn cis_title(window: WebviewWindow, title: String) {
    let _ = window.set_title(&title);
}

// The dialog commands are async, so they run on a worker thread: the plugin's blocking_*
// calls must not run on the main thread, which has to keep pumping the dialog's messages.
#[tauri::command]
async fn cis_login(window: WebviewWindow, cis: State<'_, Cis>, user: String, pass: String) -> Result<bool, String> {
    if user == "cardio1" && pass == "Test-1234" {
        cis.event("login_ok", obj(&[("user", json!(user))]));
        return Ok(true);
    }
    cis.event("login_fail", obj(&[("user", json!(user))]));
    message(&window, &cis, "Invalid user ID or password.", MessageDialogKind::Error);
    Ok(false)
}

#[tauri::command]
async fn cis_message(window: WebviewWindow, cis: State<'_, Cis>, text: String) -> Result<String, String> {
    Ok(message(&window, &cis, &text, MessageDialogKind::Info))
}

#[tauri::command]
async fn cis_save(window: WebviewWindow, cis: State<'_, Cis>, proc_no: String) -> Result<Option<String>, String> {
    let rec = match cis.find(&proc_no) {
        Some(r) => r.clone(),
        None => {
            cis.event("save_cancel", obj(&[("proc_no", json!(proc_no))]));
            return Ok(None);
        }
    };
    let mut dlg = window
        .dialog()
        .file()
        .set_title("Save report as")
        .set_file_name(format!("{}_cath_report.pdf", proc_no))
        .add_filter("PDF files", &["pdf"])
        .set_parent(&window);
    if let Ok(docs) = window.path().document_dir() {
        dlg = dlg.set_directory(docs);
    }
    let path = match dlg.blocking_save_file().and_then(|p| p.into_path().ok()) {
        Some(p) => p,
        None => {
            cis.event("save_cancel", obj(&[("proc_no", json!(proc_no))]));
            return Ok(None);
        }
    };
    let bytes = make_pdf(&rec);
    fs::write(&path, &bytes).map_err(|e| e.to_string())?;
    let shown = path.display().to_string();
    cis.event("saved", obj(&[("proc_no", json!(proc_no)), ("path", json!(shown)), ("bytes", json!(bytes.len()))]));
    Ok(Some(shown))
}

fn main() {
    let cis = Cis::load();
    cis.event(
        "start",
        obj(&[("seed", json!(cis.opt.seed)), ("chaos", json!(cis.opt.chaos)), ("pid", json!(std::process::id()))]),
    );
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(cis)
        .invoke_handler(tauri::generate_handler![
            cis_config, cis_rand, cis_log, cis_find, cis_title, cis_login, cis_message, cis_save
        ])
        .setup(|app| {
            WebviewWindowBuilder::new(app, "main", WebviewUrl::App("index.html".into()))
                .title("CardioSys — Sign in")
                .inner_size(1180.0, 780.0)
                .center()
                .initialization_script(BRIDGE)
                .build()?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("CardioSys Tauri failed to start");
}
