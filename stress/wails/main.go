// CardioSys — Wails v3 build of the synthetic cardiology-information-system test target.
// The page is the same renderer the Electron and Tauri builds load (../electron/renderer),
// copied to frontend/ and embedded at build time, shown in the system WebView2. For winrpa:
//   - A Go host process (cardiosys-wails.exe) whose page lives in msedgewebview2.exe children,
//     served from http://wails.localhost/ by the Go asset server.
//   - window.cis calls Go methods by name over the Wails runtime (/wails/runtime.js): each
//     call is a fetch POST to /wails/runtime that the host answers from WebView2's
//     WebResourceRequested event, with no socket and no port.
//   - No CDP from outside. Wails' own WebView2 loader sets WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS
//     (and the other WEBVIEW2_* variables) to empty before it creates the environment, in
//     every build, which also stops the HKCU policy override. Only the app can open a port,
//     through Options.Windows.AdditionalBrowserArgs: this test build does so when started
//     with --remote-debugging-port N, as an author might ship a debug switch.
//   - Wails does not copy the page title to the window, so the bridge sends each new title.
//   - Message boxes are MessageBox windows, and Save As is the common IFileSaveDialog, both
//     #32770 windows owned by the main window.
// All data is synthetic. This is a test target, not medical software.
package main

import (
	"bytes"
	"embed"
	"encoding/json"
	"fmt"
	"io/fs"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/wailsapp/wails/v3/pkg/application"
)

//go:embed frontend
var frontend embed.FS

// window.cis, as the Electron preload exposes it. A classic script, so it runs before app.js;
// it loads the Wails runtime module on first use.
const bridge = `(() => {
  const rt = import('/wails/runtime.js');
  const call = (m, ...a) => rt.then((r) => r.Call.ByName('main.Cis.' + m, ...a));
  window.cis = {
    config: () => call('Config'),
    rand: () => call('Rand'),
    log: (event, extra) => call('Log', event, extra || {}),
    find: (procNo) => call('Find', String(procNo)),
    login: (user, pass) => call('Login', user, pass),
    message: (text, buttons) => call('Message', text),
    save: (procNo) => call('Save', procNo),
  };
  const sync = () => call('Title', document.title);
  document.addEventListener('DOMContentLoaded', () => {
    sync();
    const t = document.querySelector('title');
    if (t) new MutationObserver(sync).observe(t, { childList: true, characterData: true, subtree: true });
  });
})();
`

type Cis struct {
	chaos float64
	seed  uint32
	fast  bool
	data  string
	procs []map[string]string
	mu    sync.Mutex
	rng   uint32
	log   string
	logMu sync.Mutex
	app   *application.App
	win   *application.WebviewWindow
}

func argValue(args []string, name string) (string, bool) {
	for i, a := range args {
		if a == name && i+1 < len(args) {
			return args[i+1], true
		}
	}
	return "", false
}

func findData() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	dir := filepath.Dir(exe)
	for i := 0; i < 6; i++ {
		for _, rel := range []string{"data/procedures.csv", "stress/data/procedures.csv"} {
			p := filepath.Join(dir, rel)
			if st, err := os.Stat(p); err == nil && !st.IsDir() {
				return p
			}
		}
		dir = filepath.Dir(dir)
	}
	return ""
}

func loadProcedures(file string) []map[string]string {
	raw, err := os.ReadFile(file)
	if err != nil {
		return nil
	}
	var lines []string
	for _, l := range strings.Split(strings.ReplaceAll(string(raw), "\r\n", "\n"), "\n") {
		if l != "" {
			lines = append(lines, l)
		}
	}
	if len(lines) == 0 {
		return nil
	}
	head := strings.Split(lines[0], ",")
	out := make([]map[string]string, 0, len(lines)-1)
	for _, l := range lines[1:] {
		cells := strings.Split(l, ",")
		rec := make(map[string]string, len(head))
		for i, h := range head {
			if i < len(cells) {
				rec[h] = cells[i]
			} else {
				rec[h] = ""
			}
		}
		out = append(out, rec)
	}
	return out
}

func loadCis() *Cis {
	args := os.Args[1:]
	chaos := 0.2
	if v, ok := argValue(args, "--chaos"); ok {
		if f, err := strconv.ParseFloat(v, 64); err == nil {
			chaos = math.Max(0, math.Min(1, f))
		}
	}
	seed := uint32(time.Now().UnixMilli() % 2147483647)
	if v, ok := argValue(args, "--seed"); ok {
		if n, err := strconv.ParseInt(v, 10, 64); err == nil {
			seed = uint32(n)
		}
	}
	data, ok := argValue(args, "--data")
	if !ok {
		data = findData()
	}
	fast := false
	for _, a := range args {
		if a == "--fast" {
			fast = true
		}
	}
	dir := filepath.Join(os.TempDir(), "cardiosys")
	_ = os.MkdirAll(dir, 0o755)
	c := &Cis{chaos: chaos, seed: seed, fast: fast, data: data, rng: seed,
		log: filepath.Join(dir, "wails-events.jsonl")}
	if data != "" {
		c.procs = loadProcedures(data)
	}
	return c
}

func (c *Cis) event(name string, extra map[string]any) {
	rec := map[string]any{}
	for k, v := range extra {
		rec[k] = v
	}
	rec["ts"] = time.Now().UTC().Format("2006-01-02T15:04:05.000Z")
	rec["app"] = "wails"
	rec["event"] = name
	// ts, app and event first, as the other builds write them.
	var b bytes.Buffer
	b.WriteString("{")
	keys := []string{"ts", "app", "event"}
	for k := range rec {
		if k != "ts" && k != "app" && k != "event" {
			keys = append(keys, k)
		}
	}
	for i, k := range keys {
		if i > 0 {
			b.WriteString(",")
		}
		kj, _ := json.Marshal(k)
		vj, _ := json.Marshal(rec[k])
		b.Write(kj)
		b.WriteString(":")
		b.Write(vj)
	}
	b.WriteString("}\n")
	c.logMu.Lock()
	defer c.logMu.Unlock()
	if f, err := os.OpenFile(c.log, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644); err == nil {
		_, _ = f.Write(b.Bytes())
		_ = f.Close()
	}
}

func (c *Cis) lookup(procNo string) map[string]string {
	q := strings.ToUpper(strings.TrimSpace(procNo))
	for _, p := range c.procs {
		if p["proc_no"] == q {
			return p
		}
	}
	return nil
}

// mulberry32, as the Electron build uses, so a run can be replayed with --seed.
func mulberry32(state *uint32) float64 {
	*state += 0x6d2b79f5
	t := *state
	t = (t ^ (t >> 15)) * (t | 1)
	t ^= t + (t^(t>>7))*(t|61)
	return float64(t^(t>>14)) / 4294967296.0
}

func pdfEscape(s string) string {
	var b strings.Builder
	for _, r := range s {
		if r < ' ' || r > '~' {
			r = '?'
		}
		if r == '\\' || r == '(' || r == ')' {
			b.WriteByte('\\')
		}
		b.WriteRune(r)
	}
	return b.String()
}

// One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
func makePDF(rec map[string]string) []byte {
	g := func(k string) string { return rec[k] }
	status := "Report status: DRAFT (unsigned)"
	if g("signed") == "Y" {
		status = "Report status: signed"
	}
	lines := []string{
		"CardioSys - Cardiac Catheterisation Report",
		"SYNTHETIC TEST DATA - NOT A REAL PATIENT",
		"",
		"Procedure no: " + g("proc_no"),
		fmt.Sprintf("Patient: %s   MRN: %s   DOB: %s   Sex: %s", g("patient_name"), g("mrn"), g("dob"), g("sex")),
		fmt.Sprintf("Procedure: %s   Date: %s", g("procedure"), g("proc_date")),
		"Cardiologist: " + g("cardiologist"),
		"",
		fmt.Sprintf("LVEF: %s%%   Aortic pressure: %s mmHg", g("lvef"), g("ao_pressure")),
		fmt.Sprintf("LVEDP: %s mmHg   Cardiac output: %s L/min", g("lv_edp"), g("cardiac_output")),
		"Medications: " + strings.Join(strings.Split(g("medications"), ";"), ", "),
		"",
		status,
	}
	body := make([]string, len(lines))
	for i, l := range lines {
		body[i] = "(" + pdfEscape(l) + ") Tj T*"
	}
	content := "BT /F1 11 Tf 50 790 Td 16 TL\n" + strings.Join(body, "\n") + "\nET\n"
	objs := []string{
		"<< /Type /Catalog /Pages 2 0 R >>",
		"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
		"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
		"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
		fmt.Sprintf("<< /Length %d >>\nstream\n%sendstream", len(content), content),
	}
	var out strings.Builder
	out.WriteString("%PDF-1.4\n")
	offsets := make([]int, 0, len(objs))
	for i, o := range objs {
		offsets = append(offsets, out.Len())
		fmt.Fprintf(&out, "%d 0 obj\n%s\nendobj\n", i+1, o)
	}
	xref := out.Len()
	fmt.Fprintf(&out, "xref\n0 %d\n0000000000 65535 f \n", len(objs)+1)
	for _, o := range offsets {
		fmt.Fprintf(&out, "%010d 00000 n \n", o)
	}
	fmt.Fprintf(&out, "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", len(objs)+1, xref)
	return []byte(out.String())
}

func (c *Cis) message(text string, isError bool) string {
	c.event("dialog", map[string]any{"text": text, "kind": "native"})
	d := c.app.Dialog.Info()
	if isError {
		d = c.app.Dialog.Error()
	}
	d.SetTitle("CardioSys").SetMessage(text).AttachToWindow(c.win).Show()
	c.event("dialog_answer", map[string]any{"text": text, "answer": "OK"})
	return "OK"
}

// The bound methods. Each call runs on its own goroutine, so the dialogs may block.

func (c *Cis) Config() map[string]any {
	var dp any
	if c.data != "" {
		dp = c.data
	}
	return map[string]any{"fast": c.fast, "chaos": c.chaos, "dataOk": len(c.procs) > 0, "dataPath": dp, "build": "Wails"}
}

func (c *Cis) Rand() float64 {
	c.mu.Lock()
	defer c.mu.Unlock()
	return mulberry32(&c.rng)
}

func (c *Cis) Log(event string, extra map[string]any) { c.event(event, extra) }

func (c *Cis) Find(procNo string) map[string]string { return c.lookup(procNo) }

func (c *Cis) Title(title string) { c.win.SetTitle(title) }

func (c *Cis) Login(user, pass string) bool {
	if user == "cardio1" && pass == "Test-1234" {
		c.event("login_ok", map[string]any{"user": user})
		return true
	}
	c.event("login_fail", map[string]any{"user": user})
	c.message("Invalid user ID or password.", true)
	return false
}

func (c *Cis) Message(text string) string { return c.message(text, false) }

func (c *Cis) Save(procNo string) (*string, error) {
	rec := c.lookup(procNo)
	if rec == nil {
		c.event("save_cancel", map[string]any{"proc_no": procNo})
		return nil, nil
	}
	// The builder has no SetTitle (SetMessage is for macOS), so the title goes in through
	// SetOptions; without it Windows titles the dialog "Save As".
	opts := &application.SaveFileDialogOptions{
		Title:    "Save report as",
		Filename: procNo + "_cath_report.pdf",
		Filters:  []application.FileFilter{{DisplayName: "PDF files", Pattern: "*.pdf"}},
		Window:   c.win,
	}
	if home, err := os.UserHomeDir(); err == nil {
		opts.Directory = filepath.Join(home, "Documents")
	}
	dlg := c.app.Dialog.SaveFile()
	dlg.SetOptions(opts)
	path, err := dlg.PromptForSingleSelection()
	if err != nil || path == "" {
		c.event("save_cancel", map[string]any{"proc_no": procNo})
		return nil, nil
	}
	pdf := makePDF(rec)
	if err := os.WriteFile(path, pdf, 0o644); err != nil {
		return nil, err
	}
	c.event("saved", map[string]any{"proc_no": procNo, "path": path, "bytes": len(pdf)})
	return &path, nil
}

// Serves frontend/, with the bridge script added to index.html ahead of app.js.
func assets() http.Handler {
	sub, _ := fs.Sub(frontend, "frontend")
	files := http.FileServer(http.FS(sub))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/", "/index.html":
			page, err := fs.ReadFile(sub, "index.html")
			if err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			page = bytes.Replace(page, []byte(`<script src="app.js"></script>`),
				[]byte(`<script src="cis-bridge.js"></script>`+"\n  "+`<script src="app.js"></script>`), 1)
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			_, _ = w.Write(page)
		case "/cis-bridge.js":
			w.Header().Set("Content-Type", "text/javascript; charset=utf-8")
			_, _ = w.Write([]byte(bridge))
		default:
			files.ServeHTTP(w, r)
		}
	})
}

// --remote-debugging-port N on the app's own command line, passed on to WebView2.
func browserArgs() []string {
	if v, ok := argValue(os.Args[1:], "--remote-debugging-port"); ok {
		if n, err := strconv.Atoi(v); err == nil && n >= 0 && n < 65536 {
			return []string{"--remote-debugging-port=" + strconv.Itoa(n)}
		}
	}
	return nil
}

func main() {
	cis := loadCis()
	cis.event("start", map[string]any{"seed": cis.seed, "chaos": cis.chaos, "pid": os.Getpid()})
	app := application.New(application.Options{
		Name:     "CardioSys Wails",
		Services: []application.Service{application.NewService(cis)},
		Assets:   application.AssetOptions{Handler: assets()},
		Windows:  application.WindowsOptions{AdditionalBrowserArgs: browserArgs()},
	})
	cis.app = app
	cis.win = app.Window.NewWithOptions(application.WebviewWindowOptions{
		Name:   "main",
		Title:  "CardioSys — Sign in",
		Width:  1180,
		Height: 780,
		URL:    "/",
	})
	cis.win.Center()
	if err := app.Run(); err != nil {
		cis.event("fatal", map[string]any{"error": err.Error()})
		os.Exit(1)
	}
}
