# CardioSys JavaFX (OpenJFX, Glass windows drawn by Prism). JavaFX has its own UI Automation
# provider (WinAccessible), so unlike Swing the controls are in the UIA tree, with Invoke,
# Value, Selection, Grid and Table patterns. What it puts in the robot's way:
#   - Every element's AutomationId is "JavaFX" + a counter that runs for the whole process, and
#     Node.setId() does not change it. An id is handed out when UIA first asks for a node's
#     provider, so it follows creation and query order: a dialog built again gets new ids.
#     This adapter never selects by AutomationId; it uses Name + ControlType + where the element
#     sits (which window, which part of the window).
#   - Message boxes are JavaFX Alerts: Glass windows titled "CardioSys", not #32770, so
#     cis_answer_native skips them and they are answered here (answer_inpage).
#   - The session warning is one Alert object shown again and again; every other prompt is a
#     new Alert. For both, answer_inpage records the AutomationIds of the answer button on each
#     appearance and tries the first appearance's id as a selector on the later ones (the drift
#     test). The ids are also run past winrpa's recorder check (is_stable_automation_id).
#   - Save As is FileChooser, i.e. the shell's common dialog (cis_save_as).
#   - The worklist is a virtualised TableView of 2000 rows; search selects and scrolls to the row.

javafx_sdk <- function() {
  sdk <- Sys.getenv("JAVAFX_SDK")
  if (nzchar(sdk)) return(sdk)
  d <- sort(list.files(file.path(Sys.getenv("USERPROFILE"), "winrpa-tools"), "^javafx-sdk-",
                       full.names = TRUE))
  if (!length(d)) stop("OpenJFX SDK not found (set JAVAFX_SDK)", call. = FALSE)
  d[length(d)]
}

javafx_adapter <- function(root) {
  jdk <- "C:/Program Files/Eclipse Adoptium/jdk-25.0.4.7-hotspot/bin/javaw.exe"
  classes <- file.path(root, "javafx", "build", "classes")
  chrome <- c("Close", "Minimize", "Maximize", "Restore", "System")
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n

  # Lowest Text in the main window: the status line.
  status <- function(m) {
    tr <- rpa_inspect_tree(m, max_depth = 4, max_nodes = 400)
    tr <- tr[tr$control_type == "Text" & tr$bottom > tr$top & nzchar(tr$name), , drop = FALSE]
    if (!nrow(tr)) "" else tr$name[which.max(tr$bottom)]
  }
  status_is <- function(m, s) identical(status(m), s)

  # Alerts: the app's top-level Glass windows titled "CardioSys".
  alert_rows <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || is.na(ctx$pid)) return(data.frame())
    w[w$pid == ctx$pid & w$name == "CardioSys" & startsWith(w$class_name, "GlassWndClass"), , drop = FALSE]
  }
  alert_window <- function(ctx) {
    if (!nrow(alert_rows(ctx))) return(NULL)
    tryCatch(rpa_window("^CardioSys$", pid = ctx$pid, regex = TRUE), error = function(e) NULL)
  }

  # Drift test: per prompt kind, every appearance's answer-button id, and whether the first
  # appearance's id still selects that button.
  note_ids <- function(ctx, d, text, btn, tr) {
    kind <- sub("^(No procedure found|Record not filled|Unsigned report|Session will expire|Invalid user).*",
                "\\1", text)
    msg <- tr$automation_id[tr$control_type == "Text" & tr$name == text]
    row <- data.frame(kind = kind, button = btn, button_id = info(rpa_find(d, name = btn, control_type = "Button",
                                                                           exact = TRUE))$automation_id,
                      text_id = if (length(msg)) msg[1] else NA_character_, hwnd = info(d)$hwnd,
                      id_selector_hit = NA, stringsAsFactors = FALSE)
    prev <- ctx$fx_ids[ctx$fx_ids$kind == kind & ctx$fx_ids$button == btn, , drop = FALSE]
    if (nrow(prev)) {
      # The selector a recorder would have written from the first appearance.
      hit <- tryCatch(rpa_find(d, automation_id = prev$button_id[1], control_type = "Button"),
                      error = function(e) NULL)
      row$id_selector_hit <- !is.null(hit) && identical(info(hit)$name, btn)
    }
    ctx$fx_ids <- rbind(ctx$fx_ids, row)
  }

  answer_inpage <- function(ctx) {
    if (nrow(save_as_windows(ctx$pid))) return(FALSE)
    d <- alert_window(ctx)
    if (is.null(d)) return(FALSE)
    tr <- rpa_inspect_tree(d, max_depth = 10, max_nodes = 300)
    texts <- tr$name[tr$control_type == "Text" & nzchar(tr$name) & tr$name != "CardioSys"]
    buttons <- unique(tr$name[tr$control_type == "Button" & nzchar(tr$name) & !tr$name %in% chrome])
    if (!length(texts) || !length(buttons)) return(FALSE)   # still being built
    text <- texts[[which.max(nchar(texts))]]
    if (!cis_known_prompt(text)) {
      stop(sprintf("Unknown message box in the app: '%s'; not answering it.", text), call. = FALSE)
    }
    ans <- cis_choose(ctx, text, buttons)
    note_ids(ctx, d, text, ans, tr)
    hwnd <- info(d)$hwnd
    rpa_click(rpa_find(d, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
    cis_note_dialog(ctx, "javafx-alert", text, ans)
    tryCatch(rpa_wait_for(function() !hwnd %in% alert_rows(ctx)$hwnd, timeout = 5, label = "alert to close"),
             error = function(e) NULL)
    TRUE
  }

  tab_item <- function(m, t) try_find(m, name = t, control_type = "TabItem", exact = TRUE)
  # Home is a graphic-only toolbar button: named by its tooltip if JavaFX passes it on, else the
  # leftmost unnamed button.
  home_button <- function(m) {
    b <- try_find(m, name = "Home", control_type = "Button", exact = TRUE)
    if (on_screen(b)) return(b)
    bs <- Filter(function(b) { i <- info(b); !nzchar(i$name) && i$right > i$left },
                 rpa_find_all(m, control_type = "Button", max_depth = 6))
    if (!length(bs)) stop("no Home button (named or unnamed) found", call. = FALSE)
    bs[[which.min(vapply(bs, function(b) info(b)$left, numeric(1)))]]
  }
  search_box <- function(m) {
    eds <- Filter(on_screen, rpa_find_all(m, control_type = "Edit", max_depth = 8))
    if (!length(eds)) stop("no Procedure no. field on screen", call. = FALSE)
    eds[[1]]
  }
  button <- function(m, name) {
    bs <- Filter(on_screen, rpa_find_all(m, name = name, control_type = "Button", exact = TRUE, max_depth = 10))
    if (!length(bs)) stop(sprintf("no '%s' button on screen", name), call. = FALSE)
    bs[[1]]
  }

  list(
    answer_inpage_fn = answer_inpage,

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      if (!file.exists(file.path(classes, "CardioSysFX.class"))) stop("build javafx/ first (build.cmd)", call. = FALSE)
      sdk <- javafx_sdk()
      a <- c("--module-path", normalizePath(file.path(sdk, "lib"), mustWork = TRUE),
             "--add-modules", "javafx.controls", "-Dfile.encoding=UTF-8",
             "-cp", normalizePath(classes), "CardioSysFX",
             "--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      ctx$wk <- list(sdk = basename(sdk))
      ctx$fx_ids <- data.frame()
      ctx$launched <- Sys.time()
      rpa_launch(normalizePath(jdk, mustWork = TRUE), args = a)
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$wk$cold_s <- secs(ctx$launched)
      ctx$wk$signin_class <- info(w)$class_name
      cis_login_native(ctx)
      ctx$wk$main_class <- info(ctx$main)$class_name
      ctx$wk$search_id0 <- info(button(ctx$main, "Search"))$automation_id
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(search_box(m), proc_no)
        rpa_click(button(m, "Search"), method = "mouse")
      }, function() {
        ctx$not_found || grepl(paste0("^Found ", proc_no, " at row \\d+\\. Open it\\.$"), status(m))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        b <- button(m, "Open")
        if (!isTRUE(info(b)$enabled)) stop("Open is disabled: no row selected", call. = FALSE)
        rpa_click(b, method = "mouse")
      }, function() on_screen(tab_item(m, "Summary")) && status_is(m, paste("Record open:", ctx$proc)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
                 Medications = "Medication 1", Reports = "Documents")[[t]]
      cis_step(ctx, paste("tab", t), function() {
        rpa_click(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5), method = "mouse")
      }, function() on_screen(try_find(m, name = proof, control_type = "Text", exact = TRUE)), timeout = 6)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        rpa_click(button(m, "Export PDF..."), method = "mouse")
      }, function() nrow(save_as_windows(ctx$pid)) > 0L, timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(home_button(m), method = "mouse")
      }, function() {
        s <- try_find(m, name = "Search", control_type = "Button", exact = TRUE)
        ok <- on_screen(s) && !on_screen(tab_item(m, "Summary"))
        if (ok) ctx$wk$search_id1 <- info(s)$automation_id   # the main window's ids over the run
        ok
      })
    },

    report = function(ctx) {
      wk <- ctx$wk
      cat(sprintf("  javafx (%s): launch to sign-in window %.2f s; window classes %s / %s\n", wk$sdk,
                  wk$cold_s %||% NA, wk$signin_class %||% "?", wk$main_class %||% "?"))
      cat(sprintf("  main window: Search button id %s at login, %s after the last Home\n",
                  wk$search_id0 %||% NA, wk$search_id1 %||% NA))
      ids <- ctx$fx_ids
      if (!nrow(ids)) return(invisible())
      for (k in unique(paste(ids$kind, ids$button, sep = " / "))) {
        r <- ids[paste(ids$kind, ids$button, sep = " / ") == k, , drop = FALSE]
        later <- r$id_selector_hit[-1]
        cat(sprintf("  drift %-28s %2d shown, %2d distinct button ids (%s%s), %d distinct windows; first id as selector: %d of %d later hits\n",
                    k, nrow(r), length(unique(r$button_id)), paste(utils::head(unique(r$button_id), 4), collapse = " "),
                    if (length(unique(r$button_id)) > 4) " ..." else "", length(unique(r$hwnd)),
                    sum(later, na.rm = TRUE), length(later)))
      }
      all_ids <- unique(c(ids$button_id, ids$text_id, wk$search_id0))
      all_ids <- all_ids[!is.na(all_ids) & nzchar(all_ids)]
      flag <- !vapply(all_ids, winrpa:::is_stable_automation_id, logical(1))
      cat(sprintf("  recorder check: %d of %d observed AutomationIds flagged unstable (is_stable_automation_id)\n",
                  sum(flag), length(all_ids)))
      utils::write.csv(ids, file.path(ctx$out_dir %||% ".", "javafx_ids.csv"), row.names = FALSE)
    }
  )
}
