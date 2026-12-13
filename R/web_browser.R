# Browser login / download helpers: persistent profiles, downloads, cookies,
# JavaScript dialogs, tabs and popups, and the human hand-off step.

# ---------------------------------------------------------------------------
# Small shared helpers
# ---------------------------------------------------------------------------

check_scalar_string <- function(x, arg, allow_empty = FALSE) {
  if (!is.character(x) || length(x) != 1L || is.na(x) || (!allow_empty && !nzchar(x))) {
    rlang::abort(sprintf("'%s' must be a single non-empty character string.", arg))
  }
  invisible(x)
}

check_timeout <- function(timeout, arg = "timeout") {
  if (!is.numeric(timeout) || length(timeout) != 1L || is.na(timeout) || timeout < 0) {
    rlang::abort(sprintf("'%s' must be a non-negative number of seconds.", arg))
  }
  invisible(timeout)
}

# Minimal R -> JSON serialiser for CDP parameters built from parsed JSON
# (named list -> object, unnamed list -> array, scalars -> literals).
web_to_json <- function(x) {
  if (is.null(x)) {
    return("null")
  }
  if (is.list(x)) {
    nms <- names(x)
    if (!is.null(nms) && length(x) > 0L) {
      parts <- vapply(seq_along(x), function(i) {
        paste0(cdp_json_str(nms[[i]]), ":", web_to_json(x[[i]]))
      }, character(1L))
      return(paste0("{", paste(parts, collapse = ","), "}"))
    }
    if (!is.null(nms) && length(x) == 0L) {
      return("{}")
    }
    parts <- vapply(x, web_to_json, character(1L))
    return(paste0("[", paste(parts, collapse = ","), "]"))
  }
  if (length(x) != 1L) {
    return(web_to_json(as.list(unname(x))))
  }
  if (is.na(x)) {
    return("null")
  }
  if (is.logical(x)) {
    return(if (isTRUE(x)) "true" else "false")
  }
  if (is.integer(x)) {
    return(as.character(x))
  }
  if (is.numeric(x)) {
    if (!is.finite(x)) {
      return("null")
    }
    if (x == round(x) && abs(x) < 1e15) {
      return(format(x, scientific = FALSE, trim = TRUE))
    }
    return(formatC(x, digits = 17L, format = "g"))
  }
  cdp_json_str(as.character(x))
}

web_target_id <- function(session) {
  ws <- session$ws_url %||% ""
  if (!nzchar(ws)) {
    return("")
  }
  sub(".*/devtools/page/", "", ws)
}

# ---------------------------------------------------------------------------
# Persistent profile
# ---------------------------------------------------------------------------

web_default_profile_dirs <- function() {
  lad <- Sys.getenv("LOCALAPPDATA", "")
  if (!nzchar(lad)) {
    return(character())
  }
  file.path(lad, c(
    "Google/Chrome/User Data",
    "Google/Chrome Beta/User Data",
    "Google/Chrome Dev/User Data",
    "Google/Chrome SxS/User Data",
    "Microsoft/Edge/User Data",
    "Microsoft/Edge Beta/User Data",
    "Microsoft/Edge Dev/User Data",
    "Microsoft/Edge SxS/User Data",
    "Chromium/User Data"
  ))
}

web_norm_path_key <- function(p) {
  p <- normalizePath(p, winslash = "/", mustWork = FALSE)
  tolower(sub("/+$", "", p))
}

web_validate_profile <- function(profile) {
  if (is.null(profile)) {
    return("")
  }
  check_scalar_string(profile, "profile")
  key <- web_norm_path_key(profile)
  for (d in web_default_profile_dirs()) {
    dk <- web_norm_path_key(d)
    if (identical(key, dk) || startsWith(key, paste0(dk, "/"))) {
      rlang::abort(paste0(
        "'profile' points at the browser's everyday profile (", d, "). ",
        "Chrome 136+ refuses remote debugging there, and automating it would expose ",
        "all of your signed-in sessions. Use a dedicated folder, for example ",
        "file.path(tools::R_user_dir('winrpa', 'data'), 'profiles', 'portal')."
      ))
    }
  }
  if (file.exists(profile) && !dir.exists(profile)) {
    rlang::abort("'profile' exists but is a file, not a directory.")
  }
  dir.create(profile, recursive = TRUE, showWarnings = FALSE)
  normalizePath(profile, winslash = "\\", mustWork = FALSE)
}

# ---------------------------------------------------------------------------
# Downloads
# ---------------------------------------------------------------------------

#' Capture Browser Downloads Into a Folder
#'
#' `rpa_web_download_dir()` makes the browser save downloads silently into
#' `path` (also in headless mode, where Chromium otherwise drops them) and starts
#' tracking download progress. `rpa_web_wait_download()` then waits for the
#' next completed download, renames it to the server-suggested file name and
#' returns its path, so a "log in and download the report" flow is:
#'
#' ```r
#' s <- rpa_web_launch(profile = "C:/rpa/profiles/portal", downloads = "C:/rpa/in")
#' rpa_web_goto(s, "https://portal.example.com/reports")
#' rpa_web_click(s, css = "#export-csv")
#' csv <- rpa_web_wait_download(s, pattern = "\\.csv$")
#' ```
#'
#' Each download is returned once: `rpa_web_wait_download()` always takes the
#' oldest completed download that has not been returned yet, so it is safe to
#' call it after the click, even if the file has already finished.
#'
#' @param session A `winrpa_web_session` object.
#' @param path Directory to save downloads into (created if missing).
#' @param timeout Maximum seconds to wait for the download to finish.
#' @param pattern Optional regular expression matched against the suggested
#'   file name (and the download URL); non-matching downloads are left for a
#'   later call.
#'
#' @return `rpa_web_download_dir()` invisibly returns `session`;
#'   `rpa_web_wait_download()` returns the downloaded file's absolute path;
#'   `rpa_web_downloads()` returns a data.frame describing every download seen
#'   by the session.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' s <- rpa_web_launch(headless = TRUE, downloads = tempfile("dl"))
#' rpa_web_downloads(s)
#' rpa_web_close(s)
rpa_web_download_dir <- function(session, path) {
  assert_web_session(session)
  check_scalar_string(path, "path")
  if (file.exists(path) && !dir.exists(path)) {
    rlang::abort("'path' exists but is a file, not a directory.")
  }
  dir.create(path, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(path)) {
    rlang::abort(sprintf("Could not create download directory '%s'.", path))
  }
  dir <- normalizePath(path, winslash = "\\", mustWork = TRUE)
  params <- sprintf(
    '{"behavior":"allowAndName","downloadPath":%s,"eventsEnabled":true}',
    cdp_json_str(dir)
  )
  ok <- tryCatch({
    cdp_call(session, "Browser.setDownloadBehavior", params)
    TRUE
  }, error = function(e) FALSE)
  if (!ok) {
    # Older Chromium: page-level API, files keep their suggested names.
    cdp_call(
      session,
      "Page.setDownloadBehavior",
      sprintf('{"behavior":"allow","downloadPath":%s}', cdp_json_str(dir))
    )
  }
  cpp_cdp_set_download_dir(session$ptr, dir)
  invisible(session)
}

#' @rdname rpa_web_download_dir
#' @export
rpa_web_downloads <- function(session) {
  assert_web_session(session)
  d <- cpp_cdp_downloads(session$ptr)
  data.frame(
    guid = as.character(d$guid),
    url = as.character(d$url),
    suggested_filename = as.character(d$suggested_filename),
    state = as.character(d$state),
    file_path = as.character(d$file_path),
    received_bytes = as.numeric(d$received_bytes),
    total_bytes = as.numeric(d$total_bytes),
    claimed = as.logical(d$claimed),
    stringsAsFactors = FALSE
  )
}

web_safe_filename <- function(name, fallback) {
  name <- basename(gsub("\\\\", "/", name %||% ""))
  name <- gsub("[<>:\"/\\\\|?*[:cntrl:]]", "_", name)
  name <- sub("^[. ]+", "", sub("[. ]+$", "", name))
  if (!nzchar(name)) fallback else name
}

web_unique_path <- function(dir, name) {
  cand <- file.path(dir, name)
  if (!file.exists(cand)) {
    return(cand)
  }
  has_ext <- grepl("^.+\\.[[:alnum:]]+$", name)
  ext <- if (has_ext) sub("^.*\\.", "", name) else ""
  stem <- if (has_ext) sub("\\.[[:alnum:]]+$", "", name) else name
  for (i in seq_len(9999L)) {
    nm <- if (nzchar(ext)) sprintf("%s (%d).%s", stem, i, ext) else sprintf("%s (%d)", stem, i)
    cand <- file.path(dir, nm)
    if (!file.exists(cand)) {
      return(cand)
    }
  }
  rlang::abort(sprintf("Could not find a free file name for '%s' in '%s'.", name, dir))
}

# Moves a finished download (saved as <dir>/<guid> by "allowAndName") to its
# suggested file name.
web_finalize_download <- function(dir, row) {
  candidates <- c(row$file_path, file.path(dir, row$guid),
                  file.path(dir, web_safe_filename(row$suggested_filename, row$guid)))
  candidates <- candidates[nzchar(candidates)]
  src <- candidates[file.exists(candidates)][1L]
  if (is.na(src)) {
    rlang::abort(sprintf(
      "Download '%s' completed but its file was not found in '%s'.",
      row$suggested_filename, dir
    ))
  }
  want <- web_safe_filename(row$suggested_filename, row$guid)
  if (identical(basename(src), want)) {
    return(normalizePath(src, winslash = "/", mustWork = TRUE))
  }
  dest <- web_unique_path(dirname(src), want)
  if (!file.rename(src, dest)) {
    if (file.copy(src, dest)) {
      unlink(src)
    } else {
      dest <- src
    }
  }
  normalizePath(dest, winslash = "/", mustWork = TRUE)
}

#' @rdname rpa_web_download_dir
#' @export
rpa_web_wait_download <- function(session, timeout = 60, pattern = NULL) {
  assert_web_session(session)
  check_timeout(timeout)
  if (!is.null(pattern)) {
    check_scalar_string(pattern, "pattern")
  }
  dir <- cpp_cdp_downloads(session$ptr)$dir
  if (!nzchar(dir)) {
    rlang::abort(paste0(
      "No download folder is set for this session. Pass 'downloads =' to ",
      "rpa_web_launch() or call rpa_web_download_dir() first."
    ))
  }
  matches <- function(df) {
    keep <- !df$claimed
    if (!is.null(pattern)) {
      keep <- keep & (grepl(pattern, df$suggested_filename) | grepl(pattern, df$url))
    }
    df[keep, , drop = FALSE]
  }
  label <- if (is.null(pattern)) "a browser download" else sprintf("a browser download matching '%s'", pattern)
  row <- rpa_wait_for(
    function() {
      df <- matches(rpa_web_downloads(session))
      done <- df[df$state %in% c("completed", "canceled"), , drop = FALSE]
      if (nrow(done) > 0L) done[1L, , drop = FALSE] else NULL
    },
    timeout = timeout,
    interval = 0.1,
    label = label
  )
  cpp_cdp_download_claim(session$ptr, row$guid)
  if (identical(row$state, "canceled")) {
    rlang::abort(sprintf("Browser download '%s' was canceled.", row$suggested_filename))
  }
  web_finalize_download(dir, row)
}

# ---------------------------------------------------------------------------
# Cookies
# ---------------------------------------------------------------------------

web_cookie_param_fields <- c(
  "name", "value", "url", "domain", "path", "secure", "httpOnly", "sameSite",
  "expires", "priority", "sameParty", "sourceScheme", "sourcePort", "partitionKey"
)

web_get_cookies_raw <- function(session) {
  assert_web_session(session)
  rpa_session_check(require_interactive = FALSE)
  tryCatch(
    cpp_cdp_send(session$ptr, "Storage.getCookies", "{}", 15000L),
    error = function(e) cpp_cdp_send(session$ptr, "Network.getAllCookies", "{}", 15000L)
  )
}

#' Read, Save, Restore or Clear Browser Cookies
#'
#' Use these to keep a login between runs without a persistent profile:
#' sign in once (perhaps by hand, with [rpa_pause_for_user()] for MFA), call
#' `rpa_web_cookies_save()`, and later runs call `rpa_web_cookies_load()` before
#' navigating to the site.
#'
#' **The saved file holds live session tokens. Treat it like a password**: keep
#' it outside version control and shared folders, and delete it when it is no
#' longer needed. A persistent `profile =` in [rpa_web_launch()] is usually the
#' simpler choice.
#'
#' @param session A `winrpa_web_session` object.
#' @param path JSON file to write or read.
#' @param domain Optional regular expression; only cookies whose domain
#'   matches are returned or loaded.
#'
#' @return `rpa_web_cookies()` returns a data.frame (values included);
#'   `rpa_web_cookies_save()` invisibly returns `path`;
#'   `rpa_web_cookies_load()` invisibly returns the number of cookies set;
#'   `rpa_web_cookies_clear()` invisibly returns `session`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' s <- rpa_web_launch(headless = TRUE)
#' rpa_web_cookies(s)
#' rpa_web_close(s)
rpa_web_cookies <- function(session, domain = NULL) {
  ck <- cpp_cdp_parse_json(web_get_cookies_raw(session))$cookies %||% list()
  ck <- web_filter_cookie_domain(ck, domain)
  col <- function(name, fn, na) {
    vapply(ck, function(c) {
      v <- c[[name]]
      if (is.null(v)) na else fn(v)
    }, fn(na))
  }
  data.frame(
    name = col("name", as.character, NA_character_),
    value = col("value", as.character, NA_character_),
    domain = col("domain", as.character, NA_character_),
    path = col("path", as.character, NA_character_),
    expires = col("expires", as.numeric, NA_real_),
    secure = col("secure", as.logical, NA),
    http_only = col("httpOnly", as.logical, NA),
    session = col("session", as.logical, NA),
    same_site = col("sameSite", as.character, NA_character_),
    stringsAsFactors = FALSE
  )
}

web_filter_cookie_domain <- function(ck, domain) {
  if (is.null(domain)) {
    return(ck)
  }
  check_scalar_string(domain, "domain")
  Filter(function(c) grepl(domain, c$domain %||% ""), ck)
}

#' @rdname rpa_web_cookies
#' @export
rpa_web_cookies_save <- function(session, path, domain = NULL) {
  check_scalar_string(path, "path")
  raw <- web_get_cookies_raw(session)
  if (!is.null(domain)) {
    ck <- web_filter_cookie_domain(cpp_cdp_parse_json(raw)$cookies %||% list(), domain)
    raw <- paste0('{"cookies":', web_to_json(unname(ck)), "}")
  }
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(raw, path, useBytes = TRUE)
  invisible(path)
}

# Converts saved cookies (from Storage.getCookies) into CookieParam objects:
# drops read-only fields, keeps session cookies as session cookies, and skips
# cookies that have already expired.
web_cookie_params <- function(cookies, now = as.numeric(Sys.time())) {
  out <- list()
  for (c in cookies) {
    if (!is.list(c) || is.null(c$name) || is.null(c$value)) {
      next
    }
    is_session <- isTRUE(c$session) || is.null(c$expires) ||
      !is.numeric(c$expires) || c$expires <= 0
    if (!is_session && c$expires < now) {
      next
    }
    p <- c[intersect(names(c), web_cookie_param_fields)]
    if (is_session) {
      p$expires <- NULL
    }
    out[[length(out) + 1L]] <- p
  }
  out
}

#' @rdname rpa_web_cookies
#' @export
rpa_web_cookies_load <- function(session, path, domain = NULL) {
  assert_web_session(session)
  check_scalar_string(path, "path")
  if (!file.exists(path)) {
    rlang::abort(sprintf("Cookie file '%s' does not exist.", path))
  }
  raw <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  parsed <- tryCatch(cpp_cdp_parse_json(raw), error = function(e) NULL)
  if (!is.list(parsed) || !is.list(parsed$cookies)) {
    rlang::abort(sprintf("'%s' is not a winrpa cookie file (expected {\"cookies\": [...]}).", path))
  }
  params <- web_cookie_params(web_filter_cookie_domain(parsed$cookies, domain))
  if (length(params) == 0L) {
    return(invisible(0L))
  }
  body <- paste0('{"cookies":', web_to_json(params), "}")
  tryCatch(
    cdp_call(session, "Storage.setCookies", body),
    error = function(e) cdp_call(session, "Network.setCookies", body)
  )
  invisible(length(params))
}

#' @rdname rpa_web_cookies
#' @export
rpa_web_cookies_clear <- function(session) {
  assert_web_session(session)
  tryCatch(
    cdp_call(session, "Storage.clearCookies", "{}"),
    error = function(e) cdp_call(session, "Network.clearBrowserCookies", "{}")
  )
  invisible(session)
}

# ---------------------------------------------------------------------------
# JavaScript dialogs
# ---------------------------------------------------------------------------

#' Control How JavaScript Dialogs Are Answered
#'
#' An open `alert()`, `confirm()`, `prompt()` or "leave site?" dialog freezes
#' the page, so winrpa answers every dialog immediately on its background
#' thread and records it. `rpa_web_dialog_policy()` sets the standing rule:
#'
#' * `"auto"` (default): accept `alert()` and `beforeunload`; dismiss
#'   `confirm()` and `prompt()`, so nothing is silently agreed to.
#' * `"accept"`: accept every dialog, answering prompts with `prompt_text`
#'   (or the page's default text).
#' * `"dismiss"`: dismiss every dialog.
#'
#' `rpa_web_on_dialog()` overrides the rule for the **next** dialog only.
#' Call it just before the click that opens the dialog, for example to confirm
#' a single "Delete this record?" box. `rpa_web_dialogs()` returns the history.
#'
#' @param session A `winrpa_web_session` object.
#' @param policy One of `"auto"`, `"accept"` or `"dismiss"`.
#' @param accept Logical; accept (`TRUE`) or dismiss (`FALSE`) the next dialog.
#' @param prompt_text Optional text to answer a `prompt()` with.
#'
#' @return `rpa_web_dialog_policy()` and `rpa_web_on_dialog()` invisibly return
#'   `session`; `rpa_web_dialogs()` returns a data.frame with columns `type`,
#'   `message`, `url`, `default_prompt`, `action` and `time`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' s <- rpa_web_launch(headless = TRUE)
#' rpa_web_on_dialog(s, accept = TRUE)
#' rpa_web_eval(s, "setTimeout(function(){ confirm('Proceed?') }, 0)")
#' Sys.sleep(0.3)
#' rpa_web_dialogs(s)
#' rpa_web_close(s)
rpa_web_dialog_policy <- function(session,
                                  policy = c("auto", "accept", "dismiss"),
                                  prompt_text = NULL) {
  assert_web_session(session)
  policy <- match.arg(policy)
  if (!is.null(prompt_text)) {
    check_scalar_string(prompt_text, "prompt_text", allow_empty = TRUE)
  }
  cpp_cdp_set_dialog_policy(session$ptr, policy, prompt_text %||% "")
  invisible(session)
}

#' @rdname rpa_web_dialog_policy
#' @export
rpa_web_on_dialog <- function(session, accept = TRUE, prompt_text = NULL) {
  assert_web_session(session)
  if (!is.logical(accept) || length(accept) != 1L || is.na(accept)) {
    rlang::abort("'accept' must be a single non-NA logical value.")
  }
  if (!is.null(prompt_text)) {
    check_scalar_string(prompt_text, "prompt_text", allow_empty = TRUE)
  }
  cpp_cdp_arm_dialog(session$ptr, accept, prompt_text %||% "", !is.null(prompt_text))
  invisible(session)
}

#' @rdname rpa_web_dialog_policy
#' @export
rpa_web_dialogs <- function(session) {
  assert_web_session(session)
  d <- cpp_cdp_dialogs(session$ptr)
  data.frame(
    type = as.character(d$type),
    message = as.character(d$message),
    url = as.character(d$url),
    default_prompt = as.character(d$default_prompt),
    action = as.character(d$action),
    time = as.POSIXct(as.numeric(d$timestamp_ms) / 1000, origin = "1970-01-01"),
    stringsAsFactors = FALSE
  )
}

# ---------------------------------------------------------------------------
# Tabs and popups
# ---------------------------------------------------------------------------

web_list_targets <- function(session, timeout = 5) {
  assert_web_session(session)
  body <- cpp_cdp_http_get(session$host, as.integer(session$port), "/json/list",
                           as.integer(timeout * 1000))
  tg <- cpp_cdp_parse_json(body)
  if (!is.list(tg)) {
    return(list())
  }
  Filter(function(t) identical(t$type, "page") && nzchar(t$webSocketDebuggerUrl %||% ""), tg)
}

#' List, Switch To and Close Browser Tabs
#'
#' Links with `target="_blank"`, `window.open()` and OAuth/SSO sign-in popups
#' open a new tab that the original session cannot see.
#' `rpa_web_switch_tab()` waits for such a tab and returns a new session
#' attached to it. The new session shares the browser, so do not close the
#' browser with it: use `rpa_web_close_tab()` when you are done with a popup,
#' then carry on with the original session.
#'
#' ```r
#' rpa_web_click(s, css = "#sign-in-with-sso")
#' pop <- rpa_web_switch_tab(s, url = "login\\.microsoftonline\\.com")
#' rpa_web_type(pop, Sys.getenv("SSO_USER"), css = "input[type=email]")
#' # ... popup closes itself after sign-in
#' ```
#'
#' @param session A `winrpa_web_session` object.
#' @param url,title Optional regular expressions matched against the tab's URL
#'   or title. With neither (and no `index`), the newest other tab is used.
#' @param index Optional position in `rpa_web_tabs()` instead of a pattern.
#' @param timeout Seconds to wait for a matching tab to appear and show its page.
#' @param activate Logical; bring the tab to the front (needed for real
#'   desktop input such as [rpa_mouse_click()] or for screenshots of visible
#'   browsers).
#'
#' @return `rpa_web_tabs()` returns a data.frame with columns `id`, `title`,
#'   `url` and `current`; `rpa_web_switch_tab()` returns a new
#'   `winrpa_web_session`; `rpa_web_close_tab()` invisibly returns `NULL`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' s <- rpa_web_launch(headless = TRUE)
#' rpa_web_tabs(s)
#' rpa_web_close(s)
rpa_web_tabs <- function(session) {
  tg <- web_list_targets(session)
  me <- web_target_id(session)
  data.frame(
    id = vapply(tg, function(t) as.character(t$id %||% ""), character(1L)),
    title = vapply(tg, function(t) as.character(t$title %||% ""), character(1L)),
    url = vapply(tg, function(t) as.character(t$url %||% ""), character(1L)),
    current = vapply(tg, function(t) identical(t$id, me), logical(1L)),
    stringsAsFactors = FALSE
  )
}

#' @rdname rpa_web_tabs
#' @export
rpa_web_switch_tab <- function(session,
                               url = NULL,
                               title = NULL,
                               index = NULL,
                               timeout = 10,
                               activate = TRUE) {
  assert_web_session(session)
  if (!is.null(url)) check_scalar_string(url, "url")
  if (!is.null(title)) check_scalar_string(title, "title")
  if (!is.null(index) && (!is.numeric(index) || length(index) != 1L || is.na(index) || index < 1)) {
    rlang::abort("'index' must be a positive integer.")
  }
  check_timeout(timeout)
  if (!is.logical(activate) || length(activate) != 1L || is.na(activate)) {
    rlang::abort("'activate' must be a single non-NA logical value.")
  }
  me <- web_target_id(session)
  pick <- function() {
    tg <- web_list_targets(session)
    if (!is.null(index)) {
      return(if (length(tg) >= index) tg[[as.integer(index)]] else NULL)
    }
    cand <- Filter(function(t) {
      if (identical(t$id, me)) {
        return(FALSE)
      }
      ok <- TRUE
      if (!is.null(url)) ok <- ok && grepl(url, t$url %||% "")
      if (!is.null(title)) ok <- ok && grepl(title, t$title %||% "")
      ok
    }, tg)
    # /json/list lists the most recently opened tab first.
    if (length(cand) > 0L) cand[[1L]] else NULL
  }
  desc <- c(if (!is.null(url)) sprintf("url ~ '%s'", url),
            if (!is.null(title)) sprintf("title ~ '%s'", title),
            if (!is.null(index)) sprintf("index %d", as.integer(index)))
  label <- if (length(desc)) paste("a browser tab with", paste(desc, collapse = " and ")) else "a new browser tab"
  deadline <- Sys.time() + timeout
  t <- rpa_wait_for(pick, timeout = timeout, interval = 0.1, label = label)

  rpa_session_check(require_interactive = FALSE)
  res <- cpp_cdp_connect_ws(t$webSocketDebuggerUrl, session$host, as.integer(session$port))
  child <- structure(
    c(res, list(
      pid = session$pid %||% 0L,
      browser = session$browser %||% "unknown",
      headless = isTRUE(session$headless),
      persistent_profile = FALSE,
      owns_browser = FALSE
    )),
    class = "winrpa_web_session"
  )
  pol <- cpp_cdp_dialogs(session$ptr)$policy
  if (!identical(pol, "auto")) {
    cpp_cdp_set_dialog_policy(child$ptr, pol, "")
  }
  dl <- cpp_cdp_downloads(session$ptr)$dir
  if (nzchar(dl)) {
    try(rpa_web_download_dir(child, dl), silent = TRUE)
  }
  if (isTRUE(activate)) {
    try(cpp_cdp_http_get(session$host, as.integer(session$port),
                         paste0("/json/activate/", t$id), 3000L), silent = TRUE)
  }
  web_await_first_page(session, child, t, deadline)
  child
}

# A new tab is listed under the address it is going to while it still shows its
# first, empty document, which already reports readyState "complete". Waits for
# the real page to replace it. Gives up quietly at the deadline, or when the tab
# is gone (a link that only starts a download closes its tab again).
web_await_first_page <- function(session, child, target, deadline) {
  blank <- function(u) is.null(u) || u %in% c("", "about:blank")
  if (blank(target$url)) {
    return(invisible(FALSE))
  }
  repeat {
    rpa_session_check(require_interactive = FALSE)
    href <- tryCatch(rpa_web_eval(child, "location.href"), error = function(e) "")
    if (!blank(href)) {
      return(invisible(TRUE))
    }
    # The list is only asked whether the tab still exists: once a script has run
    # in the empty document, the browser lists the tab as about:blank.
    ids <- vapply(web_list_targets(session), function(t) as.character(t$id %||% ""), character(1L))
    if (!target$id %in% ids || Sys.time() >= deadline) {
      return(invisible(FALSE))
    }
    Sys.sleep(0.05)
  }
}

#' @rdname rpa_web_tabs
#' @export
rpa_web_close_tab <- function(session) {
  assert_web_session(session)
  id <- web_target_id(session)
  if (nzchar(id)) {
    try(cpp_cdp_http_get(session$host, as.integer(session$port),
                         paste0("/json/close/", id), 3000L), silent = TRUE)
  }
  if (isTRUE(session$owns_browser)) {
    # Closing the launched tab must not orphan the browser process.
    return(rpa_web_close(session))
  }
  try(cpp_cdp_close(session$ptr), silent = TRUE)
  invisible(NULL)
}

# ---------------------------------------------------------------------------
# Human hand-off
# ---------------------------------------------------------------------------

#' Pause the Robot Until a Person Finishes a Step
#'
#' Shows a topmost Windows message box and blocks until the user clicks OK.
#' Use it for steps a robot must not do itself: multi-factor authentication,
#' CAPTCHAs, consent screens or anything that needs human judgement. winrpa
#' never tries to bypass those. Clicking Cancel stops the script with an
#' error.
#'
#' @param message Text shown to the user, for example
#'   `"Approve the sign-in on your phone, then click OK."`.
#' @param title Message box title.
#'
#' @return Invisibly returns `TRUE` when the user clicks OK.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_pause_for_user("Complete the MFA prompt in the browser, then click OK.")
rpa_pause_for_user <- function(message, title = "winrpa") {
  check_scalar_string(message, "message")
  check_scalar_string(title, "title")
  ok <- cpp_message_box(title, message)
  if (!identical(as.integer(ok), 1L)) {
    rlang::abort("Stopped: the user cancelled the pause step.")
  }
  invisible(TRUE)
}
