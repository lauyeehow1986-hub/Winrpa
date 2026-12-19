# CardioSys Wails v3 (stress/wails) and Neutralinojs (stress/neutralino): the Electron page in
# two more WebView2 hosts. Both are release builds with DevTools off.
#   Wails v3     a Go host; window.cis calls bound Go methods through the Wails runtime
#                (/wails/runtime.js, a fetch to the host). Wails' own WebView2 loader sets
#                WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS to empty before it creates the browser,
#                so a port given in the environment never opens. Only the app can ask for one
#                (Options.Windows.AdditionalBrowserArgs); this test build does so when it is
#                started with --remote-debugging-port N, as a shipped debug switch would.
#   Neutralino   a 2.5 MB C++ binary with no app code of its own; window.cis is page script
#                that calls Neutralino's native API (os, filesystem, window) as JSON over a
#                WebSocket the binary serves on 127.0.0.1. WebView2 reads the variable.
# Variants:
#   wails           CDP on 9241 via the app's own switch.
#   wails-uia       the variable is set for port 9241 (what a robot would try first); the
#                   adapter records that nothing listens, then drives the page through UIA.
#   neutralino      CDP on 9242 via the variable, as for Tauri.
#   neutralino-uia  no variable: UIA and the mouse only.
# The message boxes are MessageBox windows
# and Save As is the common dialog. All are #32770 windows of the host process.

webhost_adapter <- function(root, host = c("wails", "neutralino"), cdp = TRUE) {
  host <- match.arg(host)
  exe <- switch(host,
                wails = file.path(root, "wails", "build", "cardiosys-wails.exe"),
                neutralino = file.path(root, "neutralino", "dist", "cardiosys-neutralino",
                                       "cardiosys-neutralino-win_x64.exe"))
  port <- switch(host, wails = 9241L, neutralino = 9242L)
  page <- switch(host, wails = "http://wails\\.localhost/",
                 neutralino = "\"url\": \"http://127\\.0\\.0\\.1:[0-9]+/\"")
  # How the port is asked for: the app's own switch (Wails) or the environment (Neutralino).
  # wails-uia sets the variable anyway, to show on every launch that Wails discards it.
  by_flag <- host == "wails" && cdp
  by_env <- (host == "neutralino" && cdp) || (host == "wails" && !cdp)

  find_endpoint <- function(wait) {
    hit <- NULL
    tryCatch(rpa_wait_for(function() {
      for (h in c("127.0.0.1", "[::1]")) if (tauri_endpoint_is_app(h, port, page = page)) { hit <<- h; return(TRUE) }
      FALSE
    }, timeout = wait, label = "the app's page on the CDP port"), error = function(e) NULL)
    if (is.null(hit)) NULL else list(host = hit, port = port)
  }

  inner <- function(ctx) ctx$web_inner
  list(
    access_path = if (cdp) "cdp+uia" else "uia",

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast",
             if (by_flag) c("--remote-debugging-port", port))
      env <- if (by_env) paste0("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=", port) else character()
      ctx$launched <- Sys.time()
      rpa_launch(normalizePath(exe, mustWork = TRUE), args = a, env = env)
    },

    login = function(ctx) {
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$cold_s <- secs(ctx$launched)
      tryCatch(rpa_window_focus(w), error = function(e) NULL)
      if (cdp) {
        ep <- find_endpoint(10)
        if (is.null(ep)) stop(sprintf("No loopback address serves the app's page on port %d.", port), call. = FALSE)
        ctx$cdp <- ep
        ctx$web_inner <- electron_adapter(port = ep$port, host = ep$host)
      } else {
        if (by_env) {
          ep <- find_endpoint(4)
          ctx$port_note <- if (is.null(ep)) sprintf("variable set for port %d: nothing listens", port)
                           else sprintf("variable set for port %d: the page is on %s", port, ep$host)
        }
        ctx$web_inner <- webview2_uia_adapter()
      }
      inner(ctx)$login(ctx)
    },

    search = function(ctx, proc_no) inner(ctx)$search(ctx, proc_no),
    open = function(ctx) inner(ctx)$open(ctx),
    tab = function(ctx, t) inner(ctx)$tab(ctx, t),
    export = function(ctx) inner(ctx)$export(ctx),
    home = function(ctx) inner(ctx)$home(ctx),

    report = function(ctx) {
      cat(sprintf("  %s: launch to sign-in window %.2f s%s%s\n", ctx$app, ctx$cold_s %||% NA_real_,
                  if (!is.null(ctx$cdp)) sprintf("; CDP at %s:%d", ctx$cdp$host, ctx$cdp$port) else "; UIA only",
                  if (!is.null(ctx$port_note)) paste0("; ", ctx$port_note) else ""))
    }
  )
}
