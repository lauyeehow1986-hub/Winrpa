# CardioSys Electron: the page is driven over the Chrome DevTools Protocol (the shortcut starts
# Electron with --remote-debugging-port). Traps: button ids change on every record, two of
# the warnings are in-page modals, and the session warning plus Save As are native windows,
# which only UIA can reach.

electron_adapter <- function(port = 9233L, host = "127.0.0.1") {
  js <- function(ctx, code) rpa_web_eval(ctx$web, code)
  visible <- function(ctx, id) isTRUE(js(ctx, sprintf("!document.getElementById('%s').hidden", id)))
  btn <- function(text) sprintf("//button[normalize-space(.)='%s']", text)

  answer_inpage <- function(ctx) {
    if (is.null(ctx$web) || !visible(ctx, "modal")) return(FALSE)
    text <- js(ctx, "document.getElementById('modal-text').textContent")
    buttons <- unlist(js(ctx, "[...document.querySelectorAll('#modal-buttons button')].map(b => b.textContent)"))
    ans <- cis_choose(ctx, text, buttons)
    rpa_web_click(ctx$web, xpath = sprintf("//div[@id='modal-buttons']/button[.='%s']", ans))
    cis_note_dialog(ctx, "in-page", text, ans)
    rpa_wait_for(function() !visible(ctx, "modal"), timeout = 5, label = "in-page modal to close")
    TRUE
  }

  list(
    access_path = "cdp+uia",
    login = function(ctx) {
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$pid <- info(w)$pid
      ctx$main <- w
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      ctx$web <- rpa_web_connect(port = port, host = host, timeout = 20)
      ctx$answer_inpage <- answer_inpage
      rpa_web_wait_selector(ctx$web, css = "#user", timeout = 20)
      rpa_web_type(ctx$web, "cardio1", css = "#user")
      rpa_web_type(ctx$web, cis_password(), css = "#pass", secret = TRUE)
      rpa_web_click(ctx$web, css = "#login-btn")
      cis_until(ctx, function() visible(ctx, "view-home"), timeout = 40, label = "home view after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        rpa_web_type(ctx$web, proc_no, css = "#proc-input", clear = TRUE)
        rpa_web_click(ctx$web, css = "#search-btn")
      }, function() {
        ctx$not_found ||
          isTRUE(js(ctx, sprintf("[...document.querySelectorAll('#results tbody td')].some(td => td.textContent === '%s')", proc_no)))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        rpa_web_click(ctx$web, xpath = sprintf("//table[@id='results']//tr[td[.='%s']]", ctx$proc))
        rpa_web_click(ctx$web, css = "#open-btn")
      }, function() visible(ctx, "view-record"))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        rpa_web_click(ctx$web, xpath = sprintf("//nav[@id='tabs']/button[normalize-space(.)='%s']", t))
      }, function() identical(js(ctx, "document.querySelector('#tabs .tab.active').textContent"), t),
      timeout = 4)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        rpa_web_click(ctx$web, xpath = btn("Export PDF"))
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        rpa_web_click(ctx$web, xpath = btn("⌂ Home"))
      }, function() visible(ctx, "view-home"))
    }
  )
}
