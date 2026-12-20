#' Tell Whether a Window Belongs to a Remote-Desktop Client
#'
#' A remote session (Remote Desktop, a RemoteApp or WSLg window, Citrix, a VM console, VNC)
#' reaches the local desktop as one picture. UI Automation finds the client's own window, title
#' bar and connection bar, but none of the controls of the app inside it, however long it
#' waits. `rpa_remote_client()` says whether `target` is such a window, so a script can switch
#' to reading the screen ([rpa_ocr()], [rpa_find_text()], [rpa_find_image()]) and clicking by
#' coordinates.
#'
#' [rpa_find()] and [rpa_wait_find()] use it: a search under a remote-client window that finds
#' nothing stops at once (after at most 1 s for [rpa_wait_find()]) with an error of class
#' `winrpa_remote_session`, naming the client, instead of waiting out its timeout.
#'
#' The client is known by its window class (`TscShellContainerClass`, `RAIL_WINDOW`,
#' `Transparent Windows Client`) or by its process (`mstsc.exe`, `msrdc.exe`, `wfica32.exe`,
#' `CDViewer.exe`, `vmconnect.exe`, `vmware-remotemks.exe`, `vncviewer.exe`, `tvnviewer.exe`).
#' A VNC viewer run from its download keeps its versioned name, such as TigerVNC's
#' `vncviewer64-1.16.2.exe`, and is known by that too.
#'
#' @param target A `winrpa_element`: the client's window or anything in it.
#'
#' @return A character scalar naming the client, for example
#'   `"Remote Desktop Connection (mstsc.exe)"`, or `NA` when `target` is not in a remote-client
#'   window.
#' @seealso [rpa_ocr()], [rpa_find_text()], [rpa_find_image()]
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- try(rpa_window(class_name = "TscShellContainerClass"), silent = TRUE)
#' if (!inherits(w, "try-error")) rpa_remote_client(w)
rpa_remote_client <- function(target) {
  assert_element(target)
  rpa_session_check()
  inf <- rpa_element_info(target)
  remote_client_name(inf$class_name, process_image(inf$pid))
}

remote_client_classes <- c(
  TscShellContainerClass = "Remote Desktop Connection",
  IHWindowClass = "Remote Desktop Connection",
  RAIL_WINDOW = "RemoteApp window",
  `Transparent Windows Client` = "Citrix Workspace"
)

remote_client_images <- c(
  `mstsc.exe` = "Remote Desktop Connection",
  `msrdc.exe` = "Remote Desktop client",
  `wfica32.exe` = "Citrix Workspace",
  `cdviewer.exe` = "Citrix Workspace",
  `vmconnect.exe` = "Hyper-V Virtual Machine Connection",
  `vmware-remotemks.exe` = "VMware Horizon",
  `vncviewer.exe` = "VNC viewer",
  `tvnviewer.exe` = "TightVNC viewer"
)

# Viewers that ship as one executable keep their download name when run from it, e.g.
# TigerVNC's vncviewer64-1.16.2.exe; TightVNC's has a version too (tvnviewer-2.8.85.exe).
remote_client_image_patterns <- c(
  `^vncviewer(32|64)?([-_][0-9][0-9._]*)?\\.exe$` = "VNC viewer",
  `^tvnviewer(32|64)?([-_][0-9][0-9._]*)?\\.exe$` = "TightVNC viewer"
)

remote_client_name <- function(class_name, image) {
  image <- if (length(image) == 1L && !is.na(image)) tolower(image) else ""
  by_image <- unname(remote_client_images[image])
  if (is.na(by_image) && nzchar(image)) {
    hit <- vapply(names(remote_client_image_patterns), grepl, NA, x = image)
    if (any(hit)) by_image <- unname(remote_client_image_patterns[which(hit)[1L]])
  }
  cls <- if (length(class_name) == 1L && !is.na(class_name)) class_name else ""
  by_class <- unname(remote_client_classes[cls])
  # msrdc.exe draws WSLg and RemoteApp windows as well as full sessions: the class says which.
  if (identical(cls, "RAIL_WINDOW") && nzchar(image)) {
    return(sprintf("RemoteApp window (%s)", image))
  }
  if (!is.na(by_image)) return(sprintf("%s (%s)", by_image, image))
  if (!is.na(by_class)) return(by_class)
  NA_character_
}

# The executable's file name for a process id, from one process snapshot; NA if it has gone.
process_image <- function(pid) {
  if (length(pid) != 1L || is.na(pid) || pid <= 0) return(NA_character_)
  p <- tryCatch(cpp_process_list(), error = function(e) NULL)
  if (is.null(p)) return(NA_character_)
  hit <- p$name[p$pid == as.integer(pid)]
  if (length(hit)) hit[[1L]] else NA_character_
}

# NA, or the client's name when `parent` is in a remote-client window. Never fails.
remote_client_of <- function(parent) {
  if (is.null(parent)) return(NA_character_)
  tryCatch(rpa_remote_client(parent), error = function(e) NA_character_)
}

abort_remote_session <- function(client, sel) {
  rlang::abort(
    sprintf(paste0(
      "remote session: pixels only. The window is a %s window: the app inside it reaches this ",
      "desktop as one picture, so UI Automation sees none of its controls (looked for %s). ",
      "Read it with rpa_ocr() or rpa_find_text(), find pictures with rpa_find_image(), and click ",
      "by coordinates."), client, format(sel)),
    class = c("winrpa_remote_session", "winrpa_not_found"),
    client = client
  )
}
