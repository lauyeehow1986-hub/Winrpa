# CardioSys MFC Feature Pack: a Visual C++ MFC app with a CMFCRibbonBar, a CMFCRibbonStatusBar,
# owner-draw CMFCButtons, CMFCListCtrl lists and a CMFCPropertyGridCtrl (mfc/main.cpp).
#
# What UIA sees (through its MSAA/Win32 proxy):
#   - every windowed control: the Edits, the CMFCButtons (owner-draw, still Buttons with names),
#     the results and documents lists (SysListView32, ListItems with their cell text) and the
#     tab control's TabItems;
#   - the ribbon's elements, which have no window handles: MFC's ribbon answers MSAA for them,
#     so Home, Export PDF and Print are Buttons with names, and their enabled state follows the
#     app's ON_UPDATE_COMMAND_UI handlers;
#   - but not the property grid's rows: CMFCPropertyGridCtrl is one List ("PropertyList") with
#     no children and no Value, Text or Grid pattern, and the ribbon status bar's text is not
#     there either.
# So the adapter acts through UIA alone, and reads the property grid by OCR to check each tab
# (F-pass read-back): the tab's field names and the patient's own values must read.

mfc_exe <- function(root) file.path(root, "mfc", "build", "cardiosys-mfc.exe")

mfc_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character", encoding = "UTF-8")
  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  # OCR of the property grid only: the banner above it also holds the patient's name, so
  # reading the whole window would pass the Summary check without the grid.
  grid <- function(ctx) rpa_find(ctx$main, automation_id = "207", control_type = "List")
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    t0 <- Sys.time()
    ctx$ocr <- rpa_ocr(grid(ctx), scale = 2)
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  seen <- function(ctx, text, regex = FALSE)
    nrow(rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx))) > 0L
  # The fields each tab's grid draws (Reports shows the documents list instead).
  labels <- list(open = c("Patient", "MRN", "Date of birth", "Cardiologist"),
                 `tab Procedure` = c("Contrast volume", "Access site", "Fluoroscopy time"),
                 `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
                 `tab Medications` = c("Medication 1", "Allergy status"))

  ribbon <- function(ctx, name) rpa_find(ctx$main, name = name, control_type = "Button", exact = TRUE)
  tab_item <- function(ctx, t) try_find(ctx$main, name = t, control_type = "TabItem", exact = TRUE)
  on_home <- function(ctx) on_screen(try_find(ctx$main, automation_id = "201", control_type = "Edit")) &&
    !on_screen(tab_item(ctx, "Summary"))

  list(
    access_path = "uia(ribbon via msaa)+ocr(property grid)",

    login = function(ctx) {
      cis_login_native(ctx)
      # A failed step leaves the window as captured and what OCR read in it.
      ctx$on_fail <- function(ctx, label)
        cis_evidence(ctx, label, tryCatch(rpa_ocr(ctx$main, scale = 2), error = function(e) NULL))
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find(m, automation_id = "201", control_type = "Edit", timeout = 5), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() ctx$not_found || !is.null(try_find(m, name = proc_no, control_type = "ListItem", exact = TRUE)))
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        rpa_click(rpa_find(m, name = ctx$proc, control_type = "ListItem", exact = TRUE))
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() {
        b <- try_find(m, automation_id = "205", control_type = "Text")
        on_screen(tab_item(ctx, "Summary")) && !is.null(b) && grepl(ctx$proc, info(b)$name, fixed = TRUE)
      })
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_select(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t == "Reports") return(on_screen(try_find(m, name = "Catheterisation report", control_type = "ListItem", exact = TRUE)))
        # The grid is redrawn for the tab: its group row carries the tab's name.
        forget(ctx)
        on_screen(grid(ctx)) && seen(ctx, t)
      }, timeout = 4)
    },

    # Export PDF is a ribbon element: no window handle, found and clicked through MSAA. The
    # ribbon enables it on the Reports tab only (ON_UPDATE_COMMAND_UI, run at idle).
    export = function(ctx) {
      cis_step(ctx, "export", function() {
        rpa_click(rpa_wait_until_enabled(ribbon(ctx, "Export PDF"), timeout = 5), method = "mouse")
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        rpa_click(rpa_wait_until_enabled(ribbon(ctx, "Home"), timeout = 5), method = "mouse")
      }, function() on_home(ctx) && !isTRUE(info(ribbon(ctx, "Home"))$enabled))
    },

    verify = function(ctx, step) {
      if (!step %in% names(labels)) return(invisible(TRUE))
      ocr_verify(ctx, step, record(ctx), labels[[step]], seen, screen, forget)
    }
  )
}
