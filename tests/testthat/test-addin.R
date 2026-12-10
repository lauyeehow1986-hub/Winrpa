addin_flow <- function() {
  rpa_flow(data.frame(
    engine = "web",
    action = c("goto", "type", "type", "click"),
    target = c(NA, "#first_name", "input[name='amount']", "#save"),
    value = c("https://example.org/form", "Alice", "120", NA),
    stringsAsFactors = FALSE
  ))
}

test_that("addin_script emits plain code or a parameterised CSV loop", {
  f <- addin_flow()
  plain <- addin_script(f)
  expect_true(any(grepl("\"Alice\"", plain, fixed = TRUE)))
  expect_false(any(grepl("read.csv", plain, fixed = TRUE)))

  params <- rpa_flow_suggest_params(f)
  looped <- addin_script(f, params = params[params$value == "Alice", ], data = "people.csv", on_error = "retry")
  expect_true(any(grepl("read.csv(\"people.csv\"", looped, fixed = TRUE)))
  expect_true(any(grepl("row$first_name", looped, fixed = TRUE)))
  expect_true(any(grepl("\"120\"", looped, fixed = TRUE)))
  expect_true(any(grepl("on_error = \"retry\"", looped, fixed = TRUE)))
  expect_silent(parse(text = looped))

  # No params ticked: still a loop, values stay literal.
  expect_warning(none <- addin_script(f, params = params[0, ], data = "people.csv"), "no parameters")
  expect_true(any(grepl("\"Alice\"", none, fixed = TRUE)))
})

test_that("addin_insert prints when RStudio is not available", {
  skip_if(requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable())
  expect_output(where <- addin_insert(c("a <- 1", "b <- 2")), "a <- 1\nb <- 2", fixed = TRUE)
  expect_identical(where, "console")
})

test_that("addin_need names missing packages", {
  expect_error(addin_need("winrpaNoSuchPkg"), "install.packages(c(\"winrpaNoSuchPkg\"))", fixed = TRUE)
  expect_true(addin_need("stats"))
})

test_that("the recorder panel records, offers parameters and returns code", {
  skip_if_not_installed("shiny")
  calls <- new.env()
  calls$started <- NULL
  calls$stopped <- 0L
  calls$finished <- "unset"
  fake_status <- list(active = TRUE, stopped_by_hotkey = FALSE, captured_events = 7L)
  api <- list(
    start = function(image_dir) calls$started <- list(image_dir),
    stop = function() {
      calls$stopped <- calls$stopped + 1L
      structure(list(flow = addin_flow(), script = "x"), class = "winrpa_recording")
    },
    status = function() fake_status,
    finish = function(lines) calls$finished <- lines
  )
  shiny::testServer(addin_server(api), {
    expect_match(output$status, "Press Start")
    expect_match(output$code, "appears here")

    session$setInputs(use_images = TRUE, image_dir = "C:/imgs", use_csv = FALSE)
    session$setInputs(start = 1)
    expect_identical(calls$started, list("C:/imgs"))
    expect_true(recording())
    session$elapse(600)
    expect_match(output$status, "7 event")

    session$setInputs(stop = 1)
    expect_identical(calls$stopped, 1L)
    expect_false(recording())
    expect_match(output$status, "Recorded 4 step")
    expect_match(output$code, "\"Alice\"", fixed = TRUE)

    # CSV loop with only the first typed value ticked.
    s <- suggestions()
    expect_identical(s$value, c("Alice", "120"))
    session$setInputs(use_csv = TRUE, csv = "in.csv", on_error = "skip", params = as.character(s$step[1]))
    expect_match(output$code, "read.csv(\"in.csv\"", fixed = TRUE)
    expect_match(output$code, "row$first_name", fixed = TRUE)
    expect_match(output$code, "\"120\"", fixed = TRUE)

    session$setInputs(done = 1)
    expect_true(any(grepl("row$first_name", calls$finished, fixed = TRUE)))
  })
})

test_that("the panel stops on the hotkey and cancel discards", {
  skip_if_not_installed("shiny")
  calls <- new.env()
  calls$stopped <- 0L
  calls$finished <- "unset"
  calls$status <- list(active = TRUE, stopped_by_hotkey = FALSE, captured_events = 1L)
  api <- list(
    start = function(image_dir) invisible(TRUE),
    stop = function() {
      calls$stopped <- calls$stopped + 1L
      list(flow = addin_flow(), script = "x")
    },
    status = function() calls$status,
    finish = function(lines) calls$finished <- lines
  )
  shiny::testServer(addin_server(api), {
    session$setInputs(use_images = FALSE, use_csv = FALSE, start = 1)
    calls$status <- list(active = FALSE, stopped_by_hotkey = TRUE, captured_events = 9L)
    session$elapse(600)
    expect_identical(calls$stopped, 1L)
    expect_false(recording())

    calls$status <- list(active = TRUE, stopped_by_hotkey = FALSE, captured_events = 0L)
    session$setInputs(start = 2)
    expect_true(recording())
    session$setInputs(cancel = 1)
    expect_identical(calls$stopped, 2L)
    expect_null(calls$finished)
  })
})

test_that("a failing start is reported, not thrown", {
  skip_if_not_installed("shiny")
  api <- list(
    start = function(image_dir) stop("hooks unavailable"),
    stop = function() NULL,
    status = function() NULL,
    finish = function(lines) NULL
  )
  shiny::testServer(addin_server(api), {
    session$setInputs(use_images = FALSE, start = 1)
    expect_false(recording())
    expect_match(output$status, "Start failed: hooks unavailable")
  })
})

test_that("the addin bindings exist", {
  dcf <- read.dcf(system.file("rstudio", "addins.dcf", package = "winrpa"))
  expect_setequal(dcf[, "Binding"], c("rpa_addin_recorder", "rpa_addin_record_start", "rpa_addin_record_stop"))
  for (b in dcf[, "Binding"]) expect_true(is.function(get(b, envir = asNamespace("winrpa"))))
})
