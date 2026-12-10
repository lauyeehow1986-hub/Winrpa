# Flow model: one editable step table that both recorders produce and one
# emitter turns into R code (plain, parameterised, or looped over a CSV).

flow_actions <- list(
  desktop = c("window", "click", "toggle", "select_item", "type", "type_secret",
              "key", "scroll", "drag", "mouse_click", "image_click"),
  web = c("goto", "click", "type", "type_secret", "select", "set_files", "press", "download")
)

# Actions whose `value` is data the user may want to vary per CSV row.
flow_param_actions <- c("type", "select", "set_files", "goto")

flow_row <- function(engine,
                     action,
                     target = list(),
                     value = NA_character_,
                     secret_key = NA_character_,
                     wait = 0,
                     ts = NA_real_,
                     opts = list()) {
  list(
    engine = engine,
    action = action,
    target = target,
    value = as.character(value),
    secret_key = as.character(secret_key),
    wait = as.numeric(wait),
    ts = as.numeric(ts),
    opts = opts
  )
}

new_flow <- function(rows, engine = character()) {
  n <- length(rows)
  pick <- function(k, type, na) {
    conv <- if (identical(type, "numeric")) as.numeric else as.character
    vapply(rows, function(r) {
      v <- r[[k]]
      if (is.null(v) || length(v) == 0L) na else conv(v[[1L]])
    }, na)
  }
  flow <- structure(
    list(
      engine = pick("engine", "character", NA_character_),
      action = pick("action", "character", NA_character_),
      target = lapply(rows, function(r) r$target %||% list()),
      value = pick("value", "character", NA_character_),
      param = rep(NA_character_, n),
      secret_key = pick("secret_key", "character", NA_character_),
      wait = pick("wait", "numeric", NA_real_),
      ts = pick("ts", "numeric", NA_real_),
      opts = lapply(rows, function(r) r$opts %||% list())
    ),
    class = c("winrpa_flow", "data.frame"),
    row.names = if (n > 0L) seq_len(n) else integer()
  )
  attr(flow, "engine") <- engine
  flow
}

validate_flow <- function(flow) {
  if (!is.data.frame(flow)) {
    rlang::abort("'flow' must be a winrpa_flow data.frame.")
  }
  missing <- setdiff(c("engine", "action"), names(flow))
  if (length(missing) > 0L) {
    rlang::abort(sprintf("'flow' is missing column(s): %s.", paste(missing, collapse = ", ")))
  }
  n <- nrow(flow)
  engine_hint <- attr(flow, "engine")
  out <- as.list(flow)
  out$engine <- as.character(out$engine)
  out$action <- as.character(out$action)
  if (is.factor(out$target) || (is.logical(out$target) && all(is.na(out$target)))) {
    out$target <- as.character(out$target)
  }
  if (is.null(out$target)) {
    out$target <- rep(list(list()), n)
  } else if (is.character(out$target)) {
    # Convenience for hand-written flows: a character target is a CSS selector
    # (web) or a UIA Name (desktop).
    out$target <- Map(function(e, a, t) {
      if (is.na(t) || !nzchar(t)) {
        list()
      } else if (identical(e, "web")) {
        list(css = t)
      } else if (identical(a, "image_click")) {
        list(image = t)
      } else {
        list(name = t)
      }
    }, out$engine, out$action, out$target)
  } else if (!is.list(out$target)) {
    rlang::abort("'flow$target' must be a list column of named selector arguments.")
  }
  for (col in c("value", "param", "secret_key")) {
    out[[col]] <- if (is.null(out[[col]])) rep(NA_character_, n) else as.character(out[[col]])
  }
  for (col in c("wait", "ts")) {
    out[[col]] <- if (is.null(out[[col]])) rep(if (col == "wait") 0 else NA_real_, n) else as.numeric(out[[col]])
  }
  if (is.null(out$opts)) {
    out$opts <- rep(list(list()), n)
  }
  bad_engine <- !out$engine %in% names(flow_actions)
  if (any(bad_engine)) {
    rlang::abort(sprintf(
      "Unknown flow engine at step(s) %s; use \"desktop\" or \"web\".",
      paste(which(bad_engine), collapse = ", ")
    ))
  }
  ok_action <- mapply(function(e, a) a %in% flow_actions[[e]], out$engine, out$action)
  if (n > 0L && !all(ok_action)) {
    i <- which(!ok_action)[1L]
    rlang::abort(sprintf(
      "Unknown %s action \"%s\" at step %d. Valid actions: %s.",
      out$engine[i], out$action[i], i, paste(flow_actions[[out$engine[i]]], collapse = ", ")
    ))
  }
  out <- out[c("engine", "action", "target", "value", "param", "secret_key", "wait", "ts", "opts")]
  res <- structure(
    lapply(out, unname),
    class = c("winrpa_flow", "data.frame"),
    row.names = if (n > 0L) seq_len(n) else integer()
  )
  attr(res, "engine") <- engine_hint %||% character()
  attr(res, "web_launch") <- attr(flow, "web_launch")
  res
}

#' Editable Automation Flows: Record, Parameterise, Loop Over a CSV
#'
#' A flow is the step table behind every recording: one row per action, with
#' columns `engine` (`"desktop"` or `"web"`), `action`, `target` (a list column
#' of selector arguments such as `list(css = "#user")` or
#' `list(automation_id = "SaveBtn", control_type = "Button")`, or
#' `list(image = "ok.png")` for a desktop `image_click` step replayed with
#' [rpa_click_image()]), `value` (typed
#' text, option value, URL or key), `param` (the CSV column that replaces
#' `value`, see [rpa_flow_parameterize()]), `secret_key` (the secret read at
#' run time for password fields), `wait` (recorded pause before the step, in
#' seconds), `ts` (recording timestamp in ms) and `opts` (action options).
#'
#' [rpa_record_emit()] and [rpa_web_record_emit()] return a recording whose
#' `$flow` element is a flow, and their `$script` is `rpa_flow_emit(flow)`.
#' Edit the flow like any data.frame (drop rows, change a value), then emit it
#' again.
#'
#' @param x `NULL` (an empty flow), a `"winrpa_recording"`, or a data.frame
#'   with at least `engine` and `action` columns. A character `target` column
#'   is read as CSS selectors (web) or UIA names (desktop).
#'
#' @return A `"winrpa_flow"` data.frame.
#' @seealso [rpa_flow_emit()], [rpa_flow_parameterize()], [rpa_step()]
#' @export
#' @examples
#' f <- rpa_flow(data.frame(
#'   engine = "web",
#'   action = c("goto", "type", "click"),
#'   target = c(NA, "#name", "#save"),
#'   value = c("https://example.org/form", "Alice", NA)
#' ))
#' f
#' cat(rpa_flow_emit(rpa_flow_parameterize(f, c(name = "Alice")), data = "people.csv"),
#'     sep = "\n")
rpa_flow <- function(x = NULL) {
  if (is.null(x)) {
    return(new_flow(list()))
  }
  if (inherits(x, "winrpa_recording")) {
    if (is.null(x$flow)) {
      rlang::abort("This recording has no flow; re-create it with rpa_record_emit() or rpa_web_record_emit().")
    }
    return(validate_flow(x$flow))
  }
  if (is.data.frame(x)) {
    return(validate_flow(x))
  }
  rlang::abort("'x' must be NULL, a 'winrpa_recording', or a flow data.frame.")
}

# ---- conversion from recorder step lists ------------------------------------

flow_window_args <- function(wtitle, wclass) {
  flyout <- is_shell_flyout_window(wtitle, wclass)
  wargs <- list()
  if (flyout) {
    if (nzchar(wtitle)) {
      wargs$title <- paste0("^", escape_regex_literal(wtitle), "$")
      if (nzchar(wclass)) {
        wargs$class_name <- wclass
      }
      wargs$regex <- TRUE
    } else {
      wargs$class_name <- wclass
    }
  } else if (nzchar(wtitle)) {
    wargs$title <- wtitle
  } else if (nzchar(wclass)) {
    wargs$class_name <- wclass
  }
  list(args = wargs, flyout = flyout)
}

flow_coords <- function(st, to = FALSE) {
  out <- list(
    x = as.integer(st$x), y = as.integer(st$y),
    rel_x = as.integer(st$rel_x), rel_y = as.integer(st$rel_y),
    relative = isTRUE(st$win_has_rect)
  )
  if (to) {
    out$to_x <- as.integer(st$to_x)
    out$to_y <- as.integer(st$to_y)
    out$to_rel_x <- as.integer(st$to_rel_x)
    out$to_rel_y <- as.integer(st$to_rel_y)
  }
  out
}

flow_from_desktop_steps <- function(steps) {
  rows <- list()
  add <- function(row) rows[[length(rows) + 1L]] <<- row
  secrets <- new_secret_namer()
  current_win_key <- NULL
  prev_ts <- NA_real_

  for (st in steps) {
    gap <- if (is.na(prev_ts)) 0 else (st$timestamp_ms - prev_ts) / 1000
    prev_ts <- st$timestamp_ms

    wtitle <- clean_window_title(st$win_title)
    wclass <- as.character(st$win_class %||% "")
    if (nzchar(wtitle) || nzchar(wclass)) {
      wkey <- win_key_for_row(st)
      if (!identical(wkey, current_win_key)) {
        w <- flow_window_args(wtitle, wclass)
        add(flow_row(
          "desktop", "window",
          target = w$args, wait = gap, ts = st$timestamp_ms,
          opts = list(focus = !w$flyout, title = wtitle, class_name = wclass)
        ))
        current_win_key <- wkey
      }
    }

    if (identical(st$type, "wheel")) {
      add(flow_row(
        "desktop", "scroll",
        target = flow_coords(st), wait = gap, ts = st$timestamp_ms,
        opts = list(delta = as.integer(st$wheel_delta), horizontal = isTRUE(st$horizontal))
      ))
      next
    }
    if (identical(st$type, "key_chord")) {
      add(flow_row(
        "desktop", "key",
        value = paste(st$chord, collapse = "+"), wait = gap, ts = st$timestamp_ms,
        opts = list(chord = as.character(st$chord))
      ))
      next
    }
    if (identical(st$type, "drag")) {
      add(flow_row(
        "desktop", "drag",
        target = flow_coords(st, to = TRUE), wait = gap, ts = st$timestamp_ms,
        opts = list(button = as.character(st$button))
      ))
      next
    }

    sel <- pick_desktop_selector(st)
    if (is.null(sel)) {
      if (identical(st$type, "click") && nzchar(st$img_path %||% "")) {
        # No usable selector, but a screen patch was saved: replay by image.
        tg <- flow_coords(st)
        tg$image <- st$img_path
        tg$offset_x <- as.integer(st$x - (st$img_left + st$img_w %/% 2L))
        tg$offset_y <- as.integer(st$y - (st$img_top + st$img_h %/% 2L))
        add(flow_row(
          "desktop", "image_click",
          target = tg, wait = gap, ts = st$timestamp_ms,
          opts = list(button = as.character(st$button), clicks = as.integer(st$clicks))
        ))
      } else if (identical(st$type, "click")) {
        add(flow_row(
          "desktop", "mouse_click",
          target = flow_coords(st), wait = gap, ts = st$timestamp_ms,
          opts = list(button = as.character(st$button), clicks = as.integer(st$clicks))
        ))
      }
      next
    }

    el_opts <- list(
      el_key = el_key_for_step(st, win_key_for_row(st)),
      selector_tier = sel$tier
    )
    if (identical(st$type, "click")) {
      single_left <- identical(st$button, "left") && as.integer(st$clicks) == 1L
      action <- if (isTRUE(st$has_toggle) && identical(st$el_control_type, "CheckBox") && single_left) {
        "toggle"
      } else if (isTRUE(st$has_select) && identical(st$el_control_type, "RadioButton") && single_left) {
        "select_item"
      } else {
        "click"
      }
      add(flow_row(
        "desktop", action,
        target = sel$args, wait = gap, ts = st$timestamp_ms,
        opts = c(el_opts, list(button = as.character(st$button), clicks = as.integer(st$clicks)))
      ))
    } else if (identical(st$type, "type_secret")) {
      ctx <- wtitle
      if (!nzchar(ctx)) {
        ctx <- wclass
      }
      add(flow_row(
        "desktop", "type_secret",
        target = sel$args, secret_key = secrets$name(ctx), wait = gap, ts = st$timestamp_ms,
        opts = c(el_opts, list(secret_context = ctx))
      ))
    } else if (identical(st$type, "type")) {
      add(flow_row(
        "desktop", "type",
        target = sel$args, value = st$text, wait = gap, ts = st$timestamp_ms, opts = el_opts
      ))
    }
  }
  new_flow(rows, engine = "desktop")
}

# `steps` is the collapsed web step list; `caused_navs(i)` returns the indices
# of navigations triggered by step i (see rpa_web_record_emit()).
flow_from_web_steps <- function(steps, caused_navs, redact_passwords) {
  rows <- list()
  add <- function(row) rows[[length(rows) + 1L]] <<- row
  secrets <- new_secret_namer()
  last_secret_ctx <- "local page"
  n_steps <- length(steps)
  consumed <- logical(n_steps)
  prev_ts <- NA_real_

  for (i in seq_len(n_steps)) {
    if (consumed[i]) {
      next
    }
    st <- steps[[i]]
    gap <- if (is.na(prev_ts)) 0 else max(0, (st$timestamp_ms - prev_ts) / 1000)
    prev_ts <- st$timestamp_ms
    # The recorder marks text-based picks with an "xpath:" prefix.
    tgt <- if (startsWith(st$selector, "xpath:")) {
      list(xpath = substring(st$selector, 7L))
    } else {
      list(css = st$selector)
    }

    if (identical(st$kind, "navigate") && nzchar(st$url)) {
      add(flow_row("web", "goto", value = st$url, wait = gap, ts = st$timestamp_ms))
      consumed[caused_navs(i)] <- TRUE
    } else if (identical(st$kind, "click") && nzchar(st$selector)) {
      navs <- caused_navs(i)
      consumed[navs] <- TRUE
      add(flow_row(
        "web", "click",
        target = tgt, wait = gap, ts = st$timestamp_ms,
        opts = list(
          button = web_button_name(st$button),
          clicks = as.integer(st$clicks),
          wait_navigation = length(navs) > 0L
        )
      ))
    } else if (identical(st$kind, "input") && nzchar(st$selector)) {
      if (isTRUE(redact_passwords) && isTRUE(st$is_password)) {
        # Host-less frames (about:srcdoc iframes, data: pages) belong to the
        # site that embeds them, so they share its secret.
        ctx <- web_secret_context(st$url)
        if (nzchar(ctx)) {
          last_secret_ctx <- ctx
        } else {
          ctx <- last_secret_ctx
        }
        add(flow_row(
          "web", "type_secret",
          target = tgt, secret_key = secrets$name(ctx), wait = gap, ts = st$timestamp_ms,
          opts = list(secret_context = ctx)
        ))
      } else {
        add(flow_row("web", "type", target = tgt, value = st$value, wait = gap, ts = st$timestamp_ms))
      }
    } else if (identical(st$kind, "download")) {
      add(flow_row("web", "download", value = st$value, wait = gap, ts = st$timestamp_ms))
    } else if (identical(st$kind, "select") && nzchar(st$selector)) {
      add(flow_row("web", "select", target = tgt, value = st$value, wait = gap, ts = st$timestamp_ms))
    } else if (identical(st$kind, "file") && nzchar(st$selector)) {
      add(flow_row("web", "set_files", target = tgt, value = "path/to/file", wait = gap, ts = st$timestamp_ms))
    } else if (identical(st$kind, "key") && identical(st$key, "Enter") && nzchar(st$selector)) {
      navs <- caused_navs(i)
      consumed[navs] <- TRUE
      add(flow_row(
        "web", "press",
        target = tgt, value = "Enter", wait = gap, ts = st$timestamp_ms,
        opts = list(wait_navigation = length(navs) > 0L)
      ))
    }
  }
  new_flow(rows, engine = "web")
}

# ---- hybrid (desktop + web) recordings --------------------------------------

# Interleave two flows by timestamp (both must use the same clock). Ties keep
# the first flow's order. Each step's `wait` becomes the pause since the
# previous step of either flow, and secret keys are renumbered so a desktop
# and a browser password never share one variable.
flow_merge <- function(a, b) {
  a <- rpa_flow(a)
  b <- rpa_flow(b)
  cols <- c("engine", "action", "target", "value", "param", "secret_key", "wait", "ts", "opts")
  all <- stats::setNames(lapply(cols, function(k) c(a[[k]], b[[k]])), cols)
  n <- length(all$engine)
  ord <- order(all$ts, seq_len(n), na.last = TRUE)
  all <- lapply(all, function(col) col[ord])

  ts <- all$ts
  wait <- all$wait
  if (n >= 2L) {
    for (i in 2:n) {
      if (is.na(ts[i]) || is.na(ts[i - 1L])) {
        next
      }
      # A window row and its first step share a timestamp; both keep the pause.
      wait[i] <- if (ts[i] == ts[i - 1L]) wait[i - 1L] else max(0, (ts[i] - ts[i - 1L]) / 1000)
    }
  }
  all$wait <- wait

  namer <- new_secret_namer()
  for (i in which(!is.na(all$secret_key) & nzchar(all$secret_key))) {
    ctx <- as.character(all$opts[[i]]$secret_context %||% all$secret_key[i])
    all$secret_key[i] <- namer$name(paste(all$engine[i], ctx))
  }

  res <- structure(
    lapply(all, unname),
    class = c("winrpa_flow", "data.frame"),
    row.names = if (n > 0L) seq_len(n) else integer()
  )
  attr(res, "engine") <- unique(c(attr(a, "engine"), attr(b, "engine"), all$engine))
  attr(res, "web_launch") <- attr(b, "web_launch") %||% attr(a, "web_launch")
  validate_flow(res)
}

# Combine a desktop recording and a browser recording made at the same time
# into one. `anchor` holds the boot tick count (`tick0`) and wall-clock epoch
# ms (`epoch0`) read together when recording started.
hybrid_recording <- function(desktop_rec, web_rec, anchor, session = NULL, wait_threshold_ms = 800) {
  d <- rpa_flow(desktop_rec$flow)
  w <- rpa_flow(web_rec$flow)
  tick0 <- as.numeric(anchor$tick0 %||% NA_real_)
  epoch0 <- as.numeric(anchor$epoch0 %||% NA_real_)
  if (nrow(d) > 0L && !is.na(tick0) && !is.na(epoch0)) {
    # GetTickCount() wraps every 2^32 ms; the modulo keeps elapsed time right.
    d$ts <- epoch0 + ((d$ts - tick0) %% 2^32)
  }
  if (nrow(w) > 0L && !is.na(epoch0)) {
    # The page open when recording started has no real timestamp.
    w$ts[!is.na(w$ts) & w$ts <= 0] <- epoch0
  }
  merged <- flow_merge(d, w)
  attr(merged, "web_launch") <- if (!is.null(session)) web_launch_line(session) else attr(w, "web_launch")

  rec <- desktop_rec
  rec$flow <- merged
  rec$script <- rpa_flow_emit(merged, wait_threshold_ms = wait_threshold_ms, generalize_titles = FALSE)
  rec$mode <- "hybrid"
  rec$web_events <- web_rec$events
  rec
}

# ---- parameters --------------------------------------------------------------

flow_param_name_from_target <- function(engine, target) {
  raw <- if (identical(engine, "web")) {
    sel <- as.character(target$css %||% target$xpath %||% "")
    sel <- trimws(utils::tail(strsplit(sel, ">>>", fixed = TRUE)[[1L]], 1L) %||% "")
    attr_hit <- regmatches(
      sel,
      regexec("\\[(?:name|data-testid|data-test|aria-label|id|placeholder)\\s*=\\s*[\"']?([^\"'\\]]+)", sel, perl = TRUE)
    )[[1L]]
    id_hit <- regmatches(sel, regexec("#([A-Za-z_][A-Za-z0-9_-]*)(?!.*#)", sel, perl = TRUE))[[1L]]
    if (length(id_hit) == 2L) {
      id_hit[2L]
    } else if (length(attr_hit) == 2L) {
      attr_hit[2L]
    } else {
      sel
    }
  } else {
    as.character(target$automation_id %||% target$name %||% target$class_name %||% "")
  }
  nm <- tolower(gsub("([a-z0-9])([A-Z])", "\\1_\\2", raw %||% ""))
  nm <- gsub("[^a-z0-9]+", "_", nm)
  nm <- gsub("^_+|_+$", "", nm)
  if (!nzchar(nm)) {
    nm <- "value"
  }
  if (grepl("^[0-9]", nm)) {
    nm <- paste0("x", nm)
  }
  nm
}

#' @rdname rpa_flow_parameterize
#' @export
rpa_flow_suggest_params <- function(flow) {
  flow <- rpa_flow(flow)
  idx <- which(flow$action %in% setdiff(flow_param_actions, "goto") &
                 is.na(flow$secret_key) & is.na(flow$param))
  names_out <- vapply(idx, function(i) {
    flow_param_name_from_target(flow$engine[i], flow$target[[i]])
  }, character(1L))
  names_out <- make.unique(names_out, sep = "_")
  data.frame(
    step = idx,
    engine = flow$engine[idx],
    action = flow$action[idx],
    target = vapply(idx, function(i) flow_target_label(flow, i), character(1L)),
    value = flow$value[idx],
    name = names_out,
    stringsAsFactors = FALSE
  )
}

#' Turn Recorded Literals Into CSV Columns
#'
#' `rpa_flow_parameterize()` marks flow steps whose recorded `value` should
#' come from a data row at run time: the emitted code then uses `row$name`
#' instead of the literal. `rpa_flow_suggest_params()` lists the candidate
#' steps (typed text, `<select>` choices, file uploads) with a column name
#' derived from each target's id, name or AutomationId.
#'
#' @param flow A `"winrpa_flow"` (or a `"winrpa_recording"`).
#' @param map Which values become which columns. One of:
#'   * a named character vector or list mapping column names to the recorded
#'     literal, e.g. `c(name = "Alice", amount = "120")` (every non-secret
#'     step whose value equals the literal is parameterised);
#'   * a named list or vector of step numbers, e.g. `list(name = 3L)`;
#'   * the data.frame returned by `rpa_flow_suggest_params()` (optionally
#'     with rows removed or `name` edited).
#'
#' @return `rpa_flow_parameterize()` returns the updated flow.
#'   `rpa_flow_suggest_params()` returns a data.frame with columns `step`,
#'   `engine`, `action`, `target`, `value` and `name`.
#' @seealso [rpa_flow_emit()] to write the CSV loop.
#' @export
#' @examples
#' f <- rpa_flow(data.frame(
#'   engine = "web",
#'   action = c("goto", "type", "type", "click"),
#'   target = c(NA, "#first_name", "input[name='amount']", "#save"),
#'   value = c("https://example.org/form", "Alice", "120", NA)
#' ))
#' rpa_flow_suggest_params(f)
#' f2 <- rpa_flow_parameterize(f, rpa_flow_suggest_params(f))
#' f2$param
#' f3 <- rpa_flow_parameterize(f, c(customer = "Alice"))
#' f3$param
rpa_flow_parameterize <- function(flow, map) {
  flow <- rpa_flow(flow)
  if (is.data.frame(map)) {
    if (!all(c("step", "name") %in% names(map))) {
      rlang::abort("A data.frame 'map' needs 'step' and 'name' columns (see rpa_flow_suggest_params()).")
    }
    map <- stats::setNames(as.list(as.integer(map$step)), as.character(map$name))
  }
  if (!(is.character(map) || is.numeric(map) || is.list(map)) || length(map) == 0L) {
    rlang::abort("'map' must be a non-empty named vector, list, or suggestion data.frame.")
  }
  nms <- names(map)
  if (is.null(nms) || anyNA(nms) || any(!nzchar(nms))) {
    rlang::abort("Every entry of 'map' must be named with the CSV column it reads from.")
  }
  eligible <- flow$action %in% flow_param_actions & is.na(flow$secret_key)
  for (k in seq_along(map)) {
    col <- nms[k]
    spec <- map[[k]]
    if (is.numeric(spec)) {
      steps <- as.integer(spec)
      ok <- !is.na(steps) & steps >= 1L & steps <= nrow(flow)
      ok[ok] <- eligible[steps[ok]]
      if (length(steps) == 0L || !all(ok)) {
        rlang::abort(sprintf(
          "Step(s) %s cannot take parameter '%s': only non-secret %s steps can.",
          paste(steps[!ok], collapse = ", "), col,
          paste(flow_param_actions, collapse = "/")
        ))
      }
    } else if (is.character(spec) && length(spec) == 1L && !is.na(spec)) {
      steps <- which(eligible & !is.na(flow$value) & flow$value == spec)
      if (length(steps) == 0L) {
        rlang::abort(sprintf(
          "No %s step has the recorded value \"%s\" (for parameter '%s'). See rpa_flow_suggest_params().",
          paste(flow_param_actions, collapse = "/"), spec, col
        ))
      }
    } else {
      rlang::abort(sprintf("Entry '%s' of 'map' must be one recorded literal or step number(s).", col))
    }
    flow$param[steps] <- col
  }
  flow
}

# ---- emission ----------------------------------------------------------------

flow_known_app_suffixes <- c(
  "Excel", "Word", "PowerPoint", "Outlook", "OneNote", "Access", "Visio", "Publisher",
  "Notepad", "Notepad++", "WordPad", "Paint", "File Explorer",
  "Microsoft Edge", "Google Chrome", "Mozilla Firefox", "Brave",
  "Visual Studio Code", "RStudio", "Microsoft Teams",
  "Adobe Acrobat Reader", "Adobe Acrobat Reader DC", "Adobe Acrobat Pro",
  "Adobe Acrobat Pro DC", "Adobe Acrobat", "Foxit PDF Reader",
  "LibreOffice Calc", "LibreOffice Writer"
)

# "Book1 - Excel" -> " - Excel$" (regex). NULL when the title is not
# "<document> - <known app>".
generalize_window_title <- function(title) {
  t <- as.character(title %||% "")
  if (!nzchar(t)) {
    return(NULL)
  }
  apps <- flow_known_app_suffixes[order(-nchar(flow_known_app_suffixes))]
  for (app in apps) {
    for (sep in c(" - ", " \u2014 ")) {
      suffix <- paste0(sep, app)
      if (nchar(t) > nchar(suffix) && endsWith(t, suffix)) {
        return(paste0(escape_regex_literal(suffix), "$"))
      }
    }
  }
  NULL
}

flow_value_expr <- function(value, param) {
  if (!is.na(param)) {
    if (identical(make.names(param), param)) {
      return(paste0("row$", param))
    }
    return(sprintf("row[[%s]]", r_quote_str(param)))
  }
  r_quote_str(value %||% "")
}

flow_secret_expr <- function(key, mode) {
  if (identical(mode, "credential")) {
    sprintf("rpa_secret(%s)", r_quote_str(key))
  } else {
    sprintf("Sys.getenv(%s)", r_quote_str(key))
  }
}

flow_secrets_header <- function(flow, mode) {
  idx <- which(!is.na(flow$secret_key) & nzchar(flow$secret_key))
  if (length(idx) == 0L) {
    return(character())
  }
  keys <- flow$secret_key[idx]
  first <- idx[!duplicated(keys)]
  vars <- flow$secret_key[first]
  ctx <- vapply(first, function(i) as.character(flow$opts[[i]]$secret_context %||% ""), character(1L))
  ctx <- gsub("[\r\n]+", " ", ctx)
  ctx[!nzchar(ctx)] <- "(unnamed)"
  intro <- if (identical(mode, "credential")) {
    paste0(
      "# Secrets: rpa_secret() reads each from Windows Credential Manager (store once with ",
      "rpa_secret_set()), falling back to the environment variable of the same name:"
    )
  } else {
    "# Secrets: set these environment variables (never hard-code passwords) before running:"
  }
  c(intro, sprintf("#   %s  <- password field(s) in %s", vars, ctx))
}

flow_engines <- function(flow) {
  e <- unique(c(as.character(flow$engine), as.character(attr(flow, "engine") %||% character())))
  e[e %in% names(flow_actions)]
}

flow_setup_lines <- function(engines, web_launch = NULL, downloads = FALSE) {
  if (!is.character(web_launch) || length(web_launch) != 1L || is.na(web_launch)) {
    web_launch <- web_launch_line()
  }
  c(
    if ("desktop" %in% engines) c("rpa_try_enable_dpi_awareness()", "rpa_enable_killswitch()"),
    if ("web" %in% engines) web_launch,
    if ("web" %in% engines && isTRUE(downloads)) "rpa_web_download_dir(sess, \"downloads\")"
  )
}

# A top-level on.exit() in a source()d script runs straight after its own
# line, which would close the browser before the first step, so scripts close
# the session explicitly at the end instead (the browser is also closed when R
# exits).
flow_teardown_lines <- function(engines) {
  if ("web" %in% engines) "rpa_web_close(sess)" else character()
}

flow_click_extras <- function(opts, web = FALSE) {
  extra <- character()
  button <- as.character(opts$button %||% "left")
  if (!identical(button, "left")) {
    extra <- c(extra, sprintf("button = %s", r_quote_str(button)))
  }
  clicks <- as.integer(opts$clicks %||% 1L)
  if (!is.na(clicks) && clicks > 1L) {
    extra <- c(extra, sprintf("clicks = %dL", clicks))
  }
  if (web && isTRUE(opts$wait_navigation)) {
    extra <- c(extra, "wait_navigation = TRUE")
  }
  extra
}

# `fresh = TRUE` makes the first element lookup wait (used for loop parts,
# which may start while the previous iteration's UI is still settling).
flow_body_lines <- function(flow, wait_threshold_ms, generalize, secret_mode, fresh = FALSE) {
  lines <- character()
  emit <- function(...) lines <<- c(lines, ...)
  el_key <- NULL
  el_var <- NULL
  el_counter <- 0L
  win_info <- FALSE
  win_pending <- isTRUE(fresh)
  # The last desktop window, re-found and re-focused when desktop steps
  # resume after browser steps (the browser may now be in front).
  last_win <- NULL
  prev_engine <- NA_character_
  emit_window <- function(wargs, focus) {
    emit(sprintf("win <- rpa_wait_window(%s)", format_named_call_args(wargs)))
    if (!identical(focus, FALSE)) emit("rpa_window_focus(win)")
    el_key <<- NULL
    el_var <<- NULL
    win_info <<- FALSE
    win_pending <<- TRUE
  }

  ensure_win_info <- function() {
    if (!win_info) {
      emit("win_info <- rpa_element_info(win)")
      win_info <<- TRUE
    }
  }
  xy <- function(tg, rel, abs_x, abs_y) {
    if (isTRUE(tg$relative)) {
      sprintf("win_info$left + %dL, win_info$top + %dL", as.integer(tg[[rel[1L]]]), as.integer(tg[[rel[2L]]]))
    } else {
      sprintf("%dL, %dL", as.integer(tg[[abs_x]]), as.integer(tg[[abs_y]]))
    }
  }

  for (i in seq_len(nrow(flow))) {
    engine <- flow$engine[i]
    action <- flow$action[i]
    tg <- flow$target[[i]]
    op <- flow$opts[[i]]
    wait_ms <- round(1000 * (flow$wait[i] %||% 0), 6)
    if (is.na(wait_ms)) {
      wait_ms <- 0
    }
    val_expr <- flow_value_expr(flow$value[i], flow$param[i])
    after_web <- identical(prev_engine, "web")
    prev_engine <- engine

    if (identical(engine, "web")) {
      sel <- format_named_call_args(tg)
      switch(
        action,
        goto = emit(sprintf("rpa_web_goto(sess, %s)", val_expr), "rpa_web_wait_network_idle(sess)"),
        click = {
          extra <- flow_click_extras(op, web = TRUE)
          suffix <- if (length(extra) > 0L) paste0(", ", paste(extra, collapse = ", ")) else ""
          emit(sprintf("rpa_web_click(sess, %s%s)", sel, suffix))
          if (isTRUE(op$wait_navigation)) emit("rpa_web_wait_network_idle(sess)")
        },
        type = emit(sprintf("rpa_web_type(sess, %s, %s, clear = TRUE)", val_expr, sel)),
        type_secret = emit(sprintf(
          "rpa_web_type(sess, %s, %s, clear = TRUE, secret = TRUE)",
          flow_secret_expr(flow$secret_key[i], secret_mode), sel
        )),
        select = emit(sprintf("rpa_web_select(sess, %s, %s)", val_expr, sel)),
        set_files = emit(sprintf("rpa_web_set_files(sess, files = %s, %s)", val_expr, sel)),
        press = {
          nav <- if (isTRUE(op$wait_navigation)) ", wait_navigation = TRUE" else ""
          emit(sprintf("rpa_web_press(sess, %s, %s%s)", val_expr, sel, nav))
          if (isTRUE(op$wait_navigation)) emit("rpa_web_wait_network_idle(sess)")
        },
        download = {
          fname <- gsub("[[:cntrl:]]", " ", as.character(flow$value[i] %||% ""))
          if (!is.na(fname) && nzchar(fname)) emit(sprintf("# Recorded download: %s", fname))
          emit("dl <- rpa_web_wait_download(sess, timeout = 120)", "message(\"Downloaded \", dl)")
        }
      )
      next
    }

    if (identical(action, "window")) {
      wargs <- tg
      if (isTRUE(generalize) && !isTRUE(wargs$regex) && !is.null(wargs$title)) {
        g <- generalize_window_title(wargs$title)
        if (!is.null(g)) {
          wargs$title <- g
          wargs$regex <- TRUE
        }
      }
      if (length(wargs) > 0L) {
        emit_window(wargs, op$focus)
        last_win <- list(args = wargs, focus = op$focus)
      }
      el_key <- NULL
      el_var <- NULL
      win_info <- FALSE
      win_pending <- TRUE
      next
    }
    if (after_web && !is.null(last_win)) {
      emit_window(last_win$args, last_win$focus)
    }

    use_wait <- win_pending || wait_ms > wait_threshold_ms
    win_pending <- FALSE
    pause <- if (wait_ms > wait_threshold_ms) sprintf("Sys.sleep(%.2f)", wait_ms / 1000) else character()

    if (identical(action, "scroll")) {
      if (isTRUE(tg$relative)) ensure_win_info()
      emit(sprintf("rpa_mouse_move(%s)", xy(tg, c("rel_x", "rel_y"), "x", "y")))
      delta <- as.integer(op$delta %||% 0L)
      emit(if (isTRUE(op$horizontal)) {
        sprintf("rpa_mouse_scroll(delta = %dL, horizontal = TRUE)", delta)
      } else {
        sprintf("rpa_mouse_scroll(delta = %dL)", delta)
      })
      next
    }
    if (identical(action, "key")) {
      chord <- as.character(op$chord %||% strsplit(flow$value[i] %||% "", "+", fixed = TRUE)[[1L]])
      if (length(chord) == 1L) {
        emit(sprintf("rpa_key_chord(%s)", r_quote_str(chord)))
      } else {
        emit(sprintf("rpa_key_chord(c(%s))", paste(vapply(chord, r_quote_str, character(1L)), collapse = ", ")))
      }
      if (identical(tolower(chord), "win") || identical(tolower(chord), c("win", "s"))) {
        emit("Sys.sleep(0.4)")
      }
      next
    }
    if (identical(action, "drag")) {
      emit(pause)
      button <- as.character(op$button %||% "left")
      if (isTRUE(tg$relative)) ensure_win_info()
      from <- xy(tg, c("rel_x", "rel_y"), "x", "y")
      to <- xy(tg, c("to_rel_x", "to_rel_y"), "to_x", "to_y")
      emit(
        sprintf("# Drag %s from (%s) to (%s)", button, from, to),
        sprintf("rpa_mouse_drag(%s, %s, button = %s)", from, to, r_quote_str(button))
      )
      next
    }
    if (identical(action, "image_click")) {
      emit(pause)
      extra <- flow_click_extras(op)
      dx <- as.integer(tg$offset_x %||% 0L)
      dy <- as.integer(tg$offset_y %||% 0L)
      if (!is.na(dx) && !is.na(dy) && (dx != 0L || dy != 0L)) {
        extra <- c(extra, sprintf("offset = c(%d, %d)", dx, dy))
      }
      if (!is.null(tg$threshold)) {
        extra <- c(extra, sprintf("threshold = %s", format(as.numeric(tg$threshold))))
      }
      suffix <- if (length(extra) > 0L) paste0(", ", paste(extra, collapse = ", ")) else ""
      emit(sprintf("rpa_click_image(%s%s)", r_quote_str(as.character(tg$image)), suffix))
      next
    }
    if (identical(action, "mouse_click")) {
      emit(pause)
      extra <- flow_click_extras(op)
      suffix <- if (length(extra) > 0L) paste0(", ", paste(extra, collapse = ", ")) else ""
      if (isTRUE(tg$relative)) {
        ensure_win_info()
        emit(sprintf(
          "rpa_mouse_click(x = win_info$left + %dL, y = win_info$top + %dL%s)",
          as.integer(tg$rel_x), as.integer(tg$rel_y), suffix
        ))
      } else {
        emit(sprintf("rpa_mouse_click(x = %dL, y = %dL%s)", as.integer(tg$x), as.integer(tg$y), suffix))
      }
      next
    }

    # Element actions: look the element up once, reuse it for follow-up steps.
    ekey <- as.character(op$el_key %||% format_named_call_args(tg))
    if (!identical(ekey, el_key)) {
      el_counter <- el_counter + 1L
      el_var <- sprintf("el_%d", el_counter)
      el_key <- ekey
      find_fn <- if (use_wait) "rpa_wait_find" else "rpa_find"
      emit(sprintf("%s <- %s(win, %s)", el_var, find_fn, format_named_call_args(tg)))
    }
    switch(
      action,
      toggle = emit(sprintf("rpa_toggle(%s)", el_var)),
      select_item = emit(sprintf("rpa_select(%s)", el_var)),
      click = {
        extra <- flow_click_extras(op)
        emit(if (length(extra) == 0L) {
          sprintf("rpa_click(%s)", el_var)
        } else {
          sprintf("rpa_click(%s, %s)", el_var, paste(extra, collapse = ", "))
        })
      },
      type = emit(sprintf("rpa_type(%s, %s)", el_var, val_expr)),
      type_secret = emit(sprintf(
        "rpa_type(%s, %s, secret = TRUE)", el_var, flow_secret_expr(flow$secret_key[i], secret_mode)
      ))
    )
  }
  lines
}

#' Generate R Code From a Flow, Optionally Looping Over a CSV File
#'
#' Without `data`, returns the same straight-line script the recorders emit
#' (parameterised steps read from a `row <- list(...)` block holding the
#' recorded values). With `data`, the steps run once per CSV row inside
#' [rpa_step()], which times each row, captures a screenshot and DOM/UIA dump
#' on failure, retries, and records everything in [rpa_run_log()].
#'
#' @param flow A `"winrpa_flow"` or `"winrpa_recording"`.
#' @param data Optional path of the CSV file the generated script reads (it
#'   need not exist yet). Columns are read as text, so `row$amount` is
#'   `"120"`, not `120`. When the file exists, its header is checked against
#'   the flow's parameters.
#' @param on_error What the loop does when a row fails: `"stop"` the run,
#'   `"skip"` to the next row (with a warning), or `"retry"` the row (see
#'   `retries`) and then stop.
#' @param retries Extra attempts per row before `on_error` applies. `NULL`
#'   means 2 for `on_error = "retry"` and 0 otherwise.
#' @param loop Optional integer vector of the flow steps to repeat per row.
#'   Steps before it run once before the loop (for example the login), steps
#'   after it run once after. Defaults to every step.
#' @param file Optional path; the script is written there as well as
#'   returned.
#' @param wait_threshold_ms Recorded pauses longer than this make element
#'   lookups use [rpa_wait_find()] (and coordinate clicks sleep first).
#' @param generalize_titles Logical; replace document-specific window titles
#'   of well-known apps (`"Book1 - Excel"`) with a regex matching any document
#'   (`" - Excel$"`). `NULL` (default) means `TRUE` when `data` is given.
#' @param secrets How generated code reads password fields: `"env"`
#'   (`Sys.getenv()`) or `"credential"` ([rpa_secret()]: Windows Credential
#'   Manager, then the environment variable).
#'
#' @return A character vector of script lines (invisibly when `file` is
#'   given).
#' @seealso [rpa_flow()], [rpa_flow_parameterize()], [rpa_step()]
#' @export
#' @examples
#' f <- rpa_flow(data.frame(
#'   engine = "web",
#'   action = c("goto", "type", "type", "click"),
#'   target = c(NA, "#first_name", "#amount", "#save"),
#'   value = c("https://example.org/form", "Alice", "120", NA)
#' ))
#' f <- rpa_flow_parameterize(f, c(first_name = "Alice", amount = "120"))
#' cat(rpa_flow_emit(f), sep = "\n")
#' cat(rpa_flow_emit(f, data = "orders.csv", on_error = "skip", loop = 2:4), sep = "\n")
rpa_flow_emit <- function(flow,
                          data = NULL,
                          on_error = c("stop", "skip", "retry"),
                          retries = NULL,
                          loop = NULL,
                          file = NULL,
                          wait_threshold_ms = 800,
                          generalize_titles = NULL,
                          secrets = c("env", "credential")) {
  flow <- rpa_flow(flow)
  on_error <- match.arg(on_error)
  secrets <- match.arg(secrets)
  if (!is.null(data)) {
    check_scalar_string(data, "data")
  }
  if (!is.null(retries) && (!is.numeric(retries) || length(retries) != 1L || is.na(retries) || retries < 0)) {
    rlang::abort("'retries' must be NULL or a non-negative whole number.")
  }
  if (!is.numeric(wait_threshold_ms) || length(wait_threshold_ms) != 1L ||
      is.na(wait_threshold_ms) || wait_threshold_ms < 0) {
    rlang::abort("'wait_threshold_ms' must be a non-negative number.")
  }
  if (is.null(generalize_titles)) {
    generalize_titles <- !is.null(data)
  }
  if (!is.logical(generalize_titles) || length(generalize_titles) != 1L || is.na(generalize_titles)) {
    rlang::abort("'generalize_titles' must be NULL or a single non-NA logical value.")
  }
  if (!is.null(file)) {
    check_scalar_string(file, "file")
  }
  n <- nrow(flow)
  if (is.null(loop)) {
    loop <- seq_len(n)
  } else {
    loop <- as.integer(loop)
    if (n == 0L || anyNA(loop) || length(loop) == 0L || any(loop < 1L | loop > n) ||
        any(diff(loop) != 1L)) {
      rlang::abort(sprintf("'loop' must be a contiguous range of step numbers within 1..%d.", n))
    }
  }

  params <- unique(flow$param[!is.na(flow$param)])
  header <- c(
    "library(winrpa)",
    flow_secrets_header(flow, secrets),
    flow_setup_lines(
      flow_engines(flow), attr(flow, "web_launch"),
      downloads = any(flow$engine == "web" & flow$action == "download")
    )
  )

  if (is.null(data)) {
    body <- flow_body_lines(flow, wait_threshold_ms, generalize_titles, secrets)
    defaults <- character()
    if (length(params) > 0L) {
      vals <- vapply(params, function(p) flow$value[match(p, flow$param)] %||% "", character(1L))
      entries <- sprintf(
        "%s = %s",
        ifelse(make.names(params) == params, params, sprintf("`%s`", gsub("`", "\\\\`", params))),
        vapply(vals, r_quote_str, character(1L))
      )
      defaults <- c(
        "# Parameters (recorded values); pass data = \"file.csv\" to rpa_flow_emit() to loop instead:",
        sprintf("row <- list(%s)", paste(entries, collapse = ", "))
      )
    }
    lines <- c(header, defaults, body, flow_teardown_lines(flow_engines(flow)))
  } else {
    flow_check_csv_header(data, params)
    if (length(params) == 0L) {
      rlang::warn("The flow has no parameters, so every CSV row repeats the same recorded values. See rpa_flow_parameterize().")
    }
    # Each part (before / loop / after) looks its elements up afresh, so the
    # loop body re-finds them on every iteration.
    # An empty flow has an empty loop and nothing before or after it.
    pre <- if (length(loop) > 0L && min(loop) > 1L) seq_len(min(loop) - 1L) else integer()
    post <- if (length(loop) > 0L && max(loop) < n) seq.int(max(loop) + 1L, n) else integer()
    part <- function(idx) {
      if (length(idx) == 0L) character() else flow_body_lines(flow[idx, , drop = FALSE], wait_threshold_ms, generalize_titles, secrets, fresh = TRUE)
    }
    step_args <- sprintf("on_error = %s", r_quote_str(on_error))
    if (!is.null(retries)) {
      step_args <- c(step_args, sprintf("retries = %dL", as.integer(retries)))
    }
    loop_body <- part(loop)
    lines <- c(
      header,
      part(pre),
      sprintf(
        "rows <- utils::read.csv(%s, colClasses = \"character\", check.names = FALSE, na.strings = character(), fileEncoding = \"UTF-8-BOM\")",
        r_quote_str(data)
      ),
      "invisible(rpa_run_log(reset = TRUE))",
      "for (i in seq_len(nrow(rows))) {",
      "  row <- rows[i, , drop = FALSE]",
      "  rpa_step(sprintf(\"row %d\", i), {",
      if (length(loop_body) > 0L) paste0("    ", loop_body),
      sprintf("  }, %s)", paste(step_args, collapse = ", ")),
      "}",
      part(post),
      flow_teardown_lines(flow_engines(flow)),
      "print(rpa_run_log())"
    )
  }

  if (!is.null(file)) {
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    writeLines(lines, file, useBytes = TRUE)
    return(invisible(lines))
  }
  lines
}

flow_check_csv_header <- function(data, params) {
  if (length(params) == 0L || !file.exists(data)) {
    return(invisible(TRUE))
  }
  cols <- tryCatch(
    names(utils::read.csv(data, nrows = 1L, check.names = FALSE, colClasses = "character",
                          fileEncoding = "UTF-8-BOM")),
    error = function(e) NULL
  )
  if (is.null(cols)) {
    return(invisible(TRUE))
  }
  missing <- setdiff(params, cols)
  if (length(missing) > 0L) {
    rlang::warn(sprintf(
      "CSV '%s' has no column(s) %s used by the flow.",
      data, paste(sprintf("'%s'", missing), collapse = ", ")
    ))
  }
  invisible(TRUE)
}

# ---- printing ------------------------------------------------------------------

flow_target_label <- function(flow, i) {
  tg <- flow$target[[i]]
  if (identical(flow$action[i], "image_click")) {
    return(sprintf("image %s", basename(as.character(tg$image %||% "?"))))
  }
  if (flow$action[i] %in% c("scroll", "drag", "mouse_click")) {
    base <- if (isTRUE(tg$relative)) {
      sprintf("win+(%d,%d)", as.integer(tg$rel_x), as.integer(tg$rel_y))
    } else {
      sprintf("(%d,%d)", as.integer(tg$x), as.integer(tg$y))
    }
    if (identical(flow$action[i], "drag")) {
      to <- if (isTRUE(tg$relative)) {
        sprintf("win+(%d,%d)", as.integer(tg$to_rel_x), as.integer(tg$to_rel_y))
      } else {
        sprintf("(%d,%d)", as.integer(tg$to_x), as.integer(tg$to_y))
      }
      base <- paste(base, "->", to)
    }
    return(base)
  }
  if (length(tg) == 0L) "" else format_named_call_args(tg)
}

flow_truncate <- function(x, width = 44L) {
  x <- gsub("[\r\n\t]+", " ", x)
  ifelse(nchar(x) > width, paste0(substr(x, 1L, width - 3L), "..."), x)
}

#' @rdname rpa_flow
#' @param ... Unused.
#' @export
format.winrpa_flow <- function(x, ...) {
  # A column subset such as flow[, c("action", "value")] keeps the class but not the columns
  # the summary needs; show it as a plain data.frame instead of failing.
  if (!all(c("engine", "action", "target", "value", "secret_key", "param") %in% names(x))) {
    class(x) <- setdiff(class(x), "winrpa_flow")
    return(utils::capture.output(print(x)))
  }
  n <- nrow(x)
  params <- unique(x$param[!is.na(x$param)])
  engines <- flow_engines(x)
  head_line <- sprintf(
    "<winrpa_flow: %d step%s%s%s>",
    n, if (n == 1L) "" else "s",
    if (length(engines)) sprintf(" (%s)", paste(engines, collapse = " + ")) else "",
    if (length(params)) sprintf(", parameters: %s", paste(params, collapse = ", ")) else ""
  )
  if (n == 0L) {
    return(head_line)
  }
  value <- ifelse(
    !is.na(x$secret_key), sprintf("<secret %s>", x$secret_key),
    ifelse(!is.na(x$param), vapply(x$param, function(p) flow_value_expr(NA, p), character(1L)),
           ifelse(is.na(x$value), "", r_quote_str(x$value)))
  )
  tbl <- data.frame(
    step = seq_len(n),
    engine = x$engine,
    action = x$action,
    target = flow_truncate(vapply(seq_len(n), function(i) flow_target_label(x, i), character(1L))),
    value = flow_truncate(value, 30L),
    stringsAsFactors = FALSE
  )
  c(head_line, utils::capture.output(print(tbl, row.names = FALSE, right = FALSE)))
}

#' @rdname rpa_flow
#' @export
print.winrpa_flow <- function(x, ...) {
  cat(format(x), sep = "\n")
  invisible(x)
}
