# CardioSys Tauri 2 (stress/tauri): the Electron page, embedded in a Rust host and shown in the
# system WebView2. A release build has no DevTools of its own; CDP exists only if
# WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS is in the host's environment, so the adapter starts
# the app itself with the variable set for the child only (rpa_launch(env =)). Variants:
#   tauri        port 9240.
#   tauri-port0  port 0: Chromium picks a free port and writes it to DevToolsActivePort in the
#                WebView2 profile (%LOCALAPPDATA%\app.cardiosys.tauri\EBWebView). It writes
#                that file only for port 0; a fixed port leaves no trace on disk.
#   tauri-busy   another process holds 127.0.0.1:9240 before the app starts. WebView2 does not
#                fail: it listens on [::1]:9240 instead, so 127.0.0.1:9240 reaches the other
#                process. The adapter checks both loopback addresses for the app's own page
#                (http://tauri.localhost/) and connects to the one that serves it.
#   tauri-uia    no variable, so no CDP: the page is driven through UIA and the mouse
#                (webview2_uia_adapter), as for the WinForms WebView2 build.
# If no address serves the page, the adapter closes the app and starts it again on port 0.
# Message boxes and Save As come from tauri-plugin-dialog: a TaskDialog and the common Save As,
# both #32770 windows of the host process, answered like the Electron build's.

tauri_devtools_file <- function() {
  file.path(Sys.getenv("LOCALAPPDATA"), "app.cardiosys.tauri", "EBWebView", "DevToolsActivePort")
}

# Whether the DevTools endpoint at host:port lists the app's own page (a regex on /json/list;
# Tauri's is http://tauri.localhost/). A port held by anything else fails: refused, silent
# until the timeout, or answering without that page.
tauri_endpoint_is_app <- function(host, port, timeout = 2, page = "http://tauri\\.localhost/") {
  old <- options(timeout = timeout)
  on.exit(options(old))
  txt <- tryCatch(suppressWarnings(paste(readLines(sprintf("http://%s:%d/json/list", host, as.integer(port)),
                                                   warn = FALSE), collapse = " ")),
                  error = function(e) "")
  grepl(page, txt)
}

# Holds 127.0.0.1:port from a PowerShell process (loopback only, so no firewall prompt) and
# returns its process id. It lets go after 15 minutes if nothing stops it first.
tauri_hold_port <- function(port) {
  pidfile <- tempfile("hold-port-", fileext = ".pid")
  cmd <- sprintf(paste0("$l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,%d);$l.Start();",
                        "[IO.File]::WriteAllText('%s',[string]$PID);Start-Sleep 900"),
                 as.integer(port), normalizePath(pidfile, mustWork = FALSE))
  system2("powershell", c("-NoProfile", "-NonInteractive", "-Command", shQuote(cmd, type = "cmd")),
          wait = FALSE, invisible = TRUE)
  rpa_wait_for(function() file.exists(pidfile) && length(readLines(pidfile, warn = FALSE)) > 0L,
               timeout = 20, label = "port holder")
  pid <- as.integer(readLines(pidfile, warn = FALSE)[1])
  unlink(pidfile)
  pid
}

tauri_adapter <- function(root, mode = c("cdp", "port0", "busy", "uia")) {
  mode <- match.arg(mode)
  exe <- file.path(root, "tauri", "target", "release", "cardiosys-tauri.exe")
  fixed <- 9240L

  start <- function(ctx, port) {
    unlink(tauri_devtools_file())
    o <- ctx$opts
    a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
    env <- if (is.na(port)) character() else paste0("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=", port)
    ctx$launched <- Sys.time()
    rpa_launch(normalizePath(exe, mustWork = TRUE), args = a, env = env)
  }

  sign_in <- function(ctx) {
    w <- rpa_wait_window(cis_signin, timeout = 40)
    ctx$cold_s <- c(ctx$cold_s, secs(ctx$launched))
    tryCatch(rpa_window_focus(w), error = function(e) NULL)
    w
  }

  # Where the app's page is: list(host, port), or NULL if no loopback address serves it.
  find_endpoint <- function(asked) {
    if (asked == 0L) {
      f <- tauri_devtools_file()
      rpa_wait_for(function() file.exists(f) && length(readLines(f, warn = FALSE)) > 0L,
                   timeout = 20, label = "DevToolsActivePort")
      asked <- as.integer(readLines(f, warn = FALSE)[1])
    }
    hit <- NULL
    tryCatch(rpa_wait_for(function() {
      for (h in c("127.0.0.1", "[::1]")) if (tauri_endpoint_is_app(h, asked)) { hit <<- h; return(TRUE) }
      FALSE
    }, timeout = 10, label = "the app's page on the CDP port"), error = function(e) NULL)
    if (is.null(hit)) NULL else list(host = hit, port = asked)
  }

  inner <- function(ctx) ctx$tauri_inner
  list(
    access_path = if (mode == "uia") "uia" else "cdp+uia",

    launch = function(ctx, root, direct) {
      ctx$cold_s <- numeric()
      if (mode == "busy") ctx$holder <- tauri_hold_port(fixed)
      start(ctx, switch(mode, cdp = , busy = fixed, port0 = 0L, uia = NA_integer_))
    },

    login = function(ctx) {
      w <- sign_in(ctx)
      if (mode == "uia") {
        ctx$tauri_inner <- webview2_uia_adapter()
        return(ctx$tauri_inner$login(ctx))
      }
      asked <- if (mode == "port0") 0L else fixed
      ep <- find_endpoint(asked)
      if (is.null(ep)) {
        ctx$port_note <- sprintf("no loopback address served the page on port %d; restarted on port 0", asked)
        cat("  ", ctx$port_note, "\n", sep = "")
        old <- info(w)$pid
        tools::pskill(old)
        rpa_wait_for(function() is.null(tryCatch(rpa_window(cis_signin, pid = old), error = function(e) NULL)),
                     timeout = 10, label = "old window to close")
        Sys.sleep(1.5)   # the old WebView2 browser process lets go of the profile
        start(ctx, 0L)
        sign_in(ctx)
        ep <- find_endpoint(0L)
        if (is.null(ep)) stop("The app's page is on no CDP port, even after a restart on port 0.", call. = FALSE)
      }
      ctx$cdp <- ep
      ctx$tauri_inner <- electron_adapter(port = ep$port, host = ep$host)
      ctx$tauri_inner$login(ctx)
    },

    search = function(ctx, proc_no) inner(ctx)$search(ctx, proc_no),
    open = function(ctx) inner(ctx)$open(ctx),
    tab = function(ctx, t) inner(ctx)$tab(ctx, t),
    export = function(ctx) inner(ctx)$export(ctx),
    home = function(ctx) inner(ctx)$home(ctx),

    close = function(ctx) if (!is.null(ctx$holder)) { tools::pskill(ctx$holder); ctx$holder <- NULL },

    report = function(ctx) {
      cat(sprintf("  %s: launch to sign-in window %s s%s%s\n", ctx$app,
                  paste(sprintf("%.2f", ctx$cold_s), collapse = " + "),
                  if (!is.null(ctx$cdp)) sprintf("; CDP at %s:%d", ctx$cdp$host, ctx$cdp$port) else "; UIA only",
                  if (!is.null(ctx$port_note)) paste0("; ", ctx$port_note) else ""))
    }
  )
}
