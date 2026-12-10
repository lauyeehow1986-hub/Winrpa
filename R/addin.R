# RStudio addins: record actions and insert the generated code at the cursor.
# shiny, miniUI and rstudioapi are optional (Suggests); the quick start/stop
# addins work without shiny, and without RStudio the code is printed instead.

addin_need <- function(pkgs) {
  missing <- pkgs[!vapply(pkgs, requireNamespace, logical(1L), quietly = TRUE)]
  if (length(missing) > 0L) {
    rlang::abort(sprintf(
      "The recorder panel needs %s. Install with install.packages(c(%s)).",
      paste(missing, collapse = " and "),
      paste(sprintf("\"%s\"", missing), collapse = ", ")
    ))
  }
  invisible(TRUE)
}

# Generated script lines for a recording, optionally parameterised and looped.
addin_script <- function(flow, params = NULL, data = NULL, on_error = "skip") {
  flow <- rpa_flow(flow)
  if (!is.null(params) && nrow(params) > 0L) {
    flow <- rpa_flow_parameterize(flow, params[, c("step", "name"), drop = FALSE])
  }
  if (!is.null(data) && nzchar(data)) {
    return(rpa_flow_emit(flow, data = data, on_error = on_error))
  }
  rpa_flow_emit(flow)
}

# Insert code at the cursor of the active source editor (or a new script);
# outside RStudio, print it so it can be copied.
addin_insert <- function(lines) {
  text <- paste0(paste(lines, collapse = "\n"), "\n")
  rstudio <- requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable()
  if (!rstudio) {
    cat(text)
    return(invisible("console"))
  }
  ctx <- tryCatch(rstudioapi::getSourceEditorContext(), error = function(e) NULL)
  if (is.null(ctx) || is.null(ctx$id) || !nzchar(ctx$id)) {
    rstudioapi::documentNew(text, type = "r")
    return(invisible("new"))
  }
  rstudioapi::insertText(text = text, id = ctx$id)
  invisible("cursor")
}

# Recorder calls, swappable in tests.
addin_recorder_api <- function() {
  list(
    start = function(image_dir) rpa_record_start(image_dir = image_dir),
    stop = function() rpa_record_stop(),
    status = function() rpa_record_status(),
    finish = function(lines) shiny::stopApp(lines)
  )
}

#' RStudio addins for recording
#'
#' Record mouse and keyboard actions from RStudio's **Addins** menu and get
#' the generated R code straight into your script.
#'
#' * **Record actions (panel)** (`rpa_addin_recorder()`) opens a small panel
#'   in the Viewer. Press *Start*, do the task in other windows, then press
#'   *Stop* (or `Ctrl+Shift+F9`). The panel shows the code, lets you tick
#'   typed values to turn into CSV columns, and can wrap the steps in a loop
#'   over a CSV file. *Insert* puts the code at your cursor.
#' * **Start recording** / **Stop recording and insert code**
#'   (`rpa_addin_record_start()`, `rpa_addin_record_stop()`) do the same
#'   without the panel, so you can bind them to keyboard shortcuts
#'   (*Tools > Modify Keyboard Shortcuts*).
#'
#' RStudio's own windows are not recorded. The panel needs the shiny and
#' miniUI packages. Outside RStudio the panel opens in the browser (whose
#' clicks *are* recorded, so delete the last step) and the code is printed
#' to the console instead of inserted.
#'
#' @param image_dir For `rpa_addin_record_start()`, an optional directory for
#'   click images (see [rpa_record_start()]); defaults to
#'   `getOption("winrpa.addin_image_dir")`.
#' @return `rpa_addin_recorder()` invisibly returns the inserted code lines,
#'   or `NULL` if cancelled. `rpa_addin_record_start()` invisibly returns
#'   `TRUE`; `rpa_addin_record_stop()` invisibly returns the recording.
#' @seealso [rpa_record_start()], [rpa_flow_parameterize()], [rpa_flow_emit()]
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_addin_recorder()
rpa_addin_recorder <- function() {
  addin_need(c("shiny", "miniUI"))
  viewer <- if (requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable()) {
    shiny::paneViewer(minHeight = 500)
  } else {
    shiny::browserViewer()
  }
  lines <- shiny::runGadget(addin_ui(), addin_server(), viewer = viewer, stopOnCancel = FALSE)
  if (is.null(lines)) {
    return(invisible(NULL))
  }
  addin_insert(lines)
  invisible(lines)
}

addin_ui <- function() {
  miniUI::miniPage(
    miniUI::gadgetTitleBar(
      "winrpa recorder",
      left = miniUI::miniTitleBarCancelButton(),
      right = miniUI::miniTitleBarButton("done", "Insert", primary = TRUE)
    ),
    miniUI::miniContentPanel(
      shiny::fillRow(
        flex = c(NA, NA, 1),
        height = "40px",
        shiny::actionButton("start", "Start", class = "btn-success"),
        shiny::actionButton("stop", "Stop", class = "btn-danger"),
        shiny::div(style = "padding: 7px 12px;", shiny::textOutput("status", inline = TRUE))
      ),
      shiny::checkboxInput("use_images", "Save click images (for apps UI Automation cannot see)", FALSE),
      shiny::conditionalPanel(
        "input.use_images",
        shiny::textInput("image_dir", "Image folder", file.path(getwd(), "winrpa_images"), width = "100%")
      ),
      shiny::checkboxInput("use_csv", "Repeat for each row of a CSV file", FALSE),
      shiny::conditionalPanel(
        "input.use_csv",
        shiny::textInput("csv", "CSV file", "input.csv", width = "100%"),
        shiny::selectInput("on_error", "If a row fails", c("skip", "stop", "retry"), "skip"),
        shiny::checkboxGroupInput("params", "Typed values to read from CSV columns", choices = character())
      ),
      shiny::verbatimTextOutput("code")
    )
  )
}

addin_server <- function(api = addin_recorder_api()) {
  function(input, output, session) {
    rec <- shiny::reactiveVal(NULL)
    recording <- shiny::reactiveVal(FALSE)
    status_msg <- shiny::reactiveVal("Press Start, then do the task.")

    do_stop <- function() {
      out <- tryCatch(api$stop(), error = function(e) {
        status_msg(paste("Stop failed:", conditionMessage(e)))
        NULL
      })
      recording(FALSE)
      if (!is.null(out)) {
        rec(out)
        status_msg(sprintf("Recorded %d step(s).", nrow(rpa_flow(out$flow))))
      }
    }

    shiny::observeEvent(input$start, {
      if (isTRUE(recording())) {
        return()
      }
      dir <- if (isTRUE(input$use_images) && nzchar(input$image_dir)) input$image_dir else NULL
      ok <- tryCatch({
        api$start(dir)
        TRUE
      }, error = function(e) {
        status_msg(paste("Start failed:", conditionMessage(e)))
        FALSE
      })
      if (ok) {
        rec(NULL)
        recording(TRUE)
        status_msg("Recording... press Stop or Ctrl+Shift+F9 when done.")
      }
    })

    shiny::observeEvent(input$stop, {
      if (isTRUE(recording())) do_stop()
    })

    # Poll while recording: live event count, and catch the stop hotkey.
    shiny::observe({
      if (!isTRUE(recording())) {
        return()
      }
      shiny::invalidateLater(500)
      st <- tryCatch(api$status(), error = function(e) NULL)
      if (is.null(st)) {
        return()
      }
      if (isTRUE(st$stopped_by_hotkey) || !isTRUE(st$active)) {
        do_stop()
      } else {
        status_msg(sprintf("Recording... %d event(s). Press Stop or Ctrl+Shift+F9.", as.integer(st$captured_events %||% 0L)))
      }
    })

    suggestions <- shiny::reactive({
      r <- rec()
      if (is.null(r)) {
        return(NULL)
      }
      rpa_flow_suggest_params(r$flow)
    })

    shiny::observe({
      s <- suggestions()
      choices <- if (is.null(s) || nrow(s) == 0L) {
        character()
      } else {
        stats::setNames(as.character(s$step), sprintf("%s = \"%s\"  (%s)", s$name, s$value, s$target))
      }
      shiny::updateCheckboxGroupInput(session, "params", choices = choices, selected = choices)
    })

    script <- shiny::reactive({
      r <- rec()
      if (is.null(r)) {
        return(NULL)
      }
      if (isTRUE(input$use_csv)) {
        s <- suggestions()
        picked <- if (is.null(s)) NULL else s[as.character(s$step) %in% (input$params %||% character()), , drop = FALSE]
        addin_script(r$flow, params = picked, data = input$csv %||% "input.csv", on_error = input$on_error %||% "skip")
      } else {
        addin_script(r$flow)
      }
    })

    output$status <- shiny::renderText(status_msg())
    output$code <- shiny::renderText({
      lines <- script()
      if (is.null(lines)) "# The generated code appears here after you stop recording." else paste(lines, collapse = "\n")
    })

    shiny::observeEvent(input$done, {
      if (isTRUE(recording())) do_stop()
      api$finish(script())
    })
    shiny::observeEvent(input$cancel, {
      if (isTRUE(recording())) try(api$stop(), silent = TRUE)
      api$finish(NULL)
    })
  }
}

#' @rdname rpa_addin_recorder
#' @export
rpa_addin_record_start <- function(image_dir = getOption("winrpa.addin_image_dir")) {
  if (isTRUE(rpa_record_status()$active)) {
    message("winrpa is already recording. Use the 'Stop recording and insert code' addin or Ctrl+Shift+F9.")
    return(invisible(TRUE))
  }
  rpa_record_start(image_dir = image_dir)
  message("winrpa is recording. Do the task, then run 'Stop recording and insert code' (or press Ctrl+Shift+F9 first).")
  invisible(TRUE)
}

#' @rdname rpa_addin_recorder
#' @export
rpa_addin_record_stop <- function() {
  rec <- rpa_record_stop()
  addin_insert(rec$script)
  invisible(rec)
}
