# OCR fallback. The phrase matcher is pure R; recognition needs Windows'
# built-in OCR engine but runs on image files, so no live screen is needed.

fake_words <- function() {
  data.frame(
    text = c("Report", "Export", "PDF--", "Sign", "report", "CP-2026-0003"),
    line = c(1L, 2L, 2L, 2L, 2L, 3L),
    x = c(10L, 10L, 60L, 100L, 140L, 10L),
    y = c(5L, 30L, 30L, 30L, 30L, 60L),
    width = c(40L, 45L, 30L, 30L, 40L, 90L),
    height = c(12L, 12L, 12L, 12L, 12L, 12L),
    center_x = 0L, center_y = 0L,
    stringsAsFactors = FALSE
  )
}

test_that("ocr_match finds words and phrases with box unions", {
  w <- fake_words()
  m <- ocr_match(w, "Export PDF...")
  expect_equal(nrow(m), 1L)
  expect_equal(m$text, "Export PDF--")
  expect_equal(c(m$x, m$y, m$width, m$height), c(10L, 30L, 80L, 12L))
  expect_equal(m$center_x, 50L)

  # Case-insensitive, whole words, ordered top to bottom.
  m <- ocr_match(w, "report")
  expect_equal(nrow(m), 2L)
  expect_equal(m$line, c(1L, 2L))
  expect_equal(nrow(ocr_match(w, "port")), 0L)
  expect_equal(nrow(ocr_match(w, "report", ignore_case = FALSE)), 1L)

  # Regex matches inside a line.
  m <- ocr_match(w, "CP-\\d{4}-\\d{4}", regex = TRUE)
  expect_equal(m$text, "CP-2026-0003")
  expect_equal(nrow(ocr_match(w[0, ], "x")), 0L)
})

test_that("OCR argument checks", {
  expect_error(ocr_check_scale(0.5), "between 1 and 4")
  expect_error(ocr_check_language(""), "BCP-47")
  expect_identical(ocr_check_language(NULL), "")
  expect_error(ocr_check_text("  "), "non-empty")
  expect_error(rpa_screen_changed(1, 2), "rpa_screen_signature")
})

test_that("rpa_screen_changed compares block signatures", {
  sig <- function(px) structure(list(px = px, width = 2L, height = 2L, region = c(0L, 0L, 16L, 16L),
                                     block = 8L, source = NULL), class = "winrpa_screen_signature")
  a <- sig(c(10, 10, 10, 10))
  expect_false(rpa_screen_changed(a, sig(c(15, 10, 10, 10))))
  ch <- rpa_screen_changed(a, sig(c(200, 10, 10, 10)))
  expect_true(ch)
  expect_equal(attr(ch, "fraction"), 0.25)
})

test_that("rpa_ocr reads text from an image with the Windows OCR engine", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  f <- tempfile(fileext = ".png")
  on.exit(unlink(f), add = TRUE)
  grDevices::png(f, width = 600, height = 160, res = 96, bg = "white")
  graphics::par(mar = c(0, 0, 0, 0))
  graphics::plot.new()
  graphics::text(0.02, 0.75, "Procedure no. CP-2026-0003", adj = 0, cex = 1.2)
  graphics::text(0.02, 0.35, "Export PDF... Sign report", adj = 0, cex = 1.2)
  grDevices::dev.off()

  words <- tryCatch(rpa_ocr(image = f), error = function(e) {
    if (grepl("language pack|Activating", conditionMessage(e))) skip(conditionMessage(e))
    stop(e)
  })
  expect_s3_class(words, "data.frame")
  expect_true(all(c("text", "line", "x", "y", "width", "height") %in% names(words)))
  expect_true(any(words$text == "CP-2026-0003"))
  expect_true(nzchar(attr(words, "language")))

  m <- rpa_find_text("Export PDF", image = f)
  expect_equal(nrow(m), 1L)
  expect_true(m$y > 60 && m$y < 140)
  expect_equal(nrow(rpa_find_text("nonexistent words", image = f)), 0L)

  # A region limits the search and keeps image coordinates.
  m2 <- rpa_find_text("Sign report", image = f, region = c(0, 80, 600, 80))
  expect_equal(nrow(m2), 1L)
  expect_true(m2$y >= 80)
  expect_match(rpa_ocr_text(image = f), "Procedure")
})

test_that("rpa_ocr reads a thin region and keeps its coordinates", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  f <- tempfile(fileext = ".png")
  on.exit(unlink(f), add = TRUE)
  # One grid row: 22 pixels high, with the text starting 4 pixels from the left edge.
  grDevices::png(f, width = 420, height = 22, res = 96, bg = "#0078D7")
  graphics::par(mar = c(0, 0, 0, 0), xaxs = "i", yaxs = "i")
  graphics::plot.new()
  graphics::text(4 / 420, 0.5, "Synthetic Patient", adj = 0, cex = 1, col = "white")
  graphics::text(260 / 420, 0.5, "Coronary angiogram", adj = 0, cex = 1, col = "white")
  grDevices::dev.off()

  words <- tryCatch(rpa_ocr(image = f), error = function(e) {
    if (grepl("language pack|Activating", conditionMessage(e))) skip(conditionMessage(e))
    stop(e)
  })
  expect_setequal(words$text, c("Synthetic", "Patient", "Coronary", "angiogram"))
  # The margin added for the engine is taken off again.
  first <- words[words$text == "Synthetic", ]
  expect_true(abs(first$x - 4) <= 3)
  expect_true(first$y >= 0 && first$y + first$height <= 22)
  expect_true(abs(words$x[words$text == "Coronary"] - 260) <= 3)
})

test_that("ocr_match joins words that OCR split inside a word", {
  w <- data.frame(
    text = c("Haemodynami", "cs", "Medi", "cati", "ons", "Cardi", "ac", "output", "Record", "open:"),
    line = c(1L, 1L, 1L, 1L, 1L, 2L, 2L, 2L, 3L, 3L),
    x = c(10L, 90L, 120L, 150L, 180L, 10L, 50L, 70L, 10L, 60L),
    y = c(5L, 5L, 5L, 5L, 5L, 30L, 30L, 30L, 60L, 60L),
    width = c(78L, 14L, 28L, 26L, 22L, 38L, 16L, 40L, 45L, 35L),
    height = 12L, center_x = 0L, center_y = 0L, stringsAsFactors = FALSE
  )
  m <- ocr_match(w, "Haemodynamics")
  expect_equal(m$text, "Haemodynami cs")
  expect_equal(c(m$x, m$width), c(10L, 94L))
  expect_equal(ocr_match(w, "medications")$text, "Medi cati ons")
  expect_equal(ocr_match(w, "Cardiac output")$text, "Cardi ac output")
  expect_equal(ocr_match(w, "Record open")$text, "Record open:")
  # Still whole words: no match that starts or ends inside an OCR word.
  expect_equal(nrow(ocr_match(w, "dynamics")), 0L)
  expect_equal(nrow(ocr_match(w, "Haemodynamic")), 0L)
  expect_equal(nrow(ocr_match(w, "Medicat")), 0L)
})

test_that("rpa_find_text searches an earlier OCR result with words =", {
  w <- fake_words()
  m <- rpa_find_text("report", words = w, all = TRUE)
  expect_equal(nrow(m), 2L)
  expect_equal(nrow(rpa_find_text("report", words = w)), 1L)
  expect_equal(rpa_find_text("^CP-\\d{4}-\\d{4}$", regex = TRUE, words = w)$text, "CP-2026-0003")
  expect_error(rpa_find_text("x", words = list()), "rpa_ocr")
})
