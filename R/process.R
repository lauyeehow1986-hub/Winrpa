#' List Running Processes and Their Parents
#'
#' Returns every running process with its parent's PID, from one snapshot. A
#' console program's window belongs to its terminal host (`conhost.exe`, or
#' `WindowsTerminal.exe` with `OpenConsole.exe`), so `rpa_window()` reports
#' the host's PID, not the program's. Walk this table down from the host to
#' find the program, or use `rpa_process_descendants()`.
#'
#' A parent PID is only a hint: Windows reuses PIDs, and a parent may have
#' exited, so a process can name a parent that is no longer, or never was, its
#' parent.
#'
#' @return A data frame with columns `pid`, `parent_pid` and `name` (the
#'   executable's file name).
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' p <- rpa_processes()
#' p[p$name == "conhost.exe", ]
rpa_processes <- function() {
  res <- cpp_process_list()
  data.frame(pid = res$pid, parent_pid = res$parent_pid, name = res$name, stringsAsFactors = FALSE)
}

#' @rdname rpa_processes
#' @param pid A single process id.
#' @param procs A table from `rpa_processes()`; taken fresh when `NULL`.
#' @return `rpa_process_descendants()` returns the rows of the processes started
#'   by `pid`, directly or indirectly, with a `depth` column (1 for a child, 2 for
#'   a grandchild, ...).
#' @export
rpa_process_descendants <- function(pid, procs = NULL) {
  if (!is.numeric(pid) || length(pid) != 1L || is.na(pid)) {
    rlang::abort("'pid' must be a single process id.")
  }
  if (is.null(procs)) procs <- rpa_processes()
  out <- procs[0, , drop = FALSE]
  out$depth <- integer()
  front <- as.integer(pid)
  depth <- 0L
  seen <- as.integer(pid)
  while (length(front) && depth < 32L) {
    depth <- depth + 1L
    kids <- procs[procs$parent_pid %in% front & !procs$pid %in% seen, , drop = FALSE]
    if (!nrow(kids)) break
    kids$depth <- depth
    out <- rbind(out, kids)
    seen <- c(seen, kids$pid)
    front <- kids$pid
  }
  rownames(out) <- NULL
  out
}
