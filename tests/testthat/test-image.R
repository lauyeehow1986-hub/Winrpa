# Image-template fallback: matching runs on files, so it needs no live screen.

write_gray_bmp <- function(path, m) {
  d <- dim(m)
  m <- pmin(255L, pmax(0L, as.integer(round(m))))
  dim(m) <- d
  h <- nrow(m)
  w <- ncol(m)
  stride <- ((w * 3L + 3L) %/% 4L) * 4L
  le32 <- function(v) writeBin(as.integer(v), raw(), size = 4L, endian = "little")
  le16 <- function(v) writeBin(as.integer(v), raw(), size = 2L, endian = "little")
  px <- raw(stride * h)
  for (y in seq_len(h)) {
    row <- m[h - y + 1L, ]
    bytes <- as.raw(rep(row, each = 3L))
    off <- (y - 1L) * stride
    px[off + seq_along(bytes)] <- bytes
  }
  header <- c(
    charToRaw("BM"), le32(54L + length(px)), le32(0L), le32(54L),
    le32(40L), le32(w), le32(h), le16(1L), le16(24L), le32(0L),
    le32(length(px)), le32(2835L), le32(2835L), le32(0L), le32(0L)
  )
  writeBin(c(header, px), path)
  invisible(path)
}

noise_image <- function(w, h, seed = 1L) {
  set.seed(seed)
  # Smooth-ish random texture so downscaled matching has structure to use.
  base <- matrix(stats::runif(w * h, 0, 255), h, w)
  k <- 3L
  out <- base
  for (dy in seq_len(k) - 2L) {
    for (dx in seq_len(k) - 2L) {
      out <- out + base[pmin(h, pmax(1L, seq_len(h) + dy)), pmin(w, pmax(1L, seq_len(w) + dx))]
    }
  }
  out / (k * k + 1)
}

test_that("an exact crop is found at its position with a score near 1", {
  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  img <- noise_image(400L, 300L)
  hay <- write_gray_bmp(file.path(dir, "hay.bmp"), img)
  for (sz in list(c(10L, 12L), c(60L, 30L), c(140L, 100L))) {
    x0 <- 123L
    y0 <- 77L
    tpl <- write_gray_bmp(
      file.path(dir, sprintf("t_%d.bmp", sz[1])),
      img[(y0 + 1L):(y0 + sz[2]), (x0 + 1L):(x0 + sz[1]), drop = FALSE]
    )
    m <- rpa_find_image(tpl, haystack = hay)
    expect_s3_class(m, "data.frame")
    expect_equal(nrow(m), 1L)
    expect_equal(m$x, x0)
    expect_equal(m$y, y0)
    expect_equal(m$width, sz[1])
    expect_equal(m$height, sz[2])
    expect_equal(m$center_x, x0 + sz[1] %/% 2L)
    expect_gt(m$score, 0.999)
  }
})

test_that("matching tolerates noise and reports nothing below the threshold", {
  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  img <- noise_image(320L, 240L, seed = 7L)
  tpl <- write_gray_bmp(file.path(dir, "t.bmp"), img[51:90, 201:260])
  set.seed(3)
  noisy <- img + matrix(stats::rnorm(length(img), 0, 6), nrow(img))
  hay <- write_gray_bmp(file.path(dir, "noisy.bmp"), noisy)
  m <- rpa_find_image(tpl, haystack = hay, threshold = 0.8)
  expect_equal(c(m$x, m$y), c(200L, 50L))
  expect_lt(m$score, 1)

  other <- write_gray_bmp(file.path(dir, "other.bmp"), noise_image(320L, 240L, seed = 99L))
  none <- rpa_find_image(tpl, haystack = other, threshold = 0.9)
  expect_equal(nrow(none), 0L)
  expect_named(none, c("x", "y", "width", "height", "center_x", "center_y", "score"))
})

test_that("all = TRUE returns every copy, best first, and region limits the search", {
  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  patch <- noise_image(40L, 24L, seed = 5L)
  bg <- matrix(128, 200L, 300L)
  bg[11:34, 21:60] <- patch
  bg[121:144, 201:240] <- patch
  hay <- write_gray_bmp(file.path(dir, "two.bmp"), bg)
  tpl <- write_gray_bmp(file.path(dir, "p.bmp"), patch)

  both <- rpa_find_image(tpl, haystack = hay, all = TRUE)
  expect_equal(nrow(both), 2L)
  expect_setequal(paste(both$x, both$y), c("20 10", "200 120"))
  expect_true(all(diff(both$score) <= 0))

  one <- rpa_find_image(tpl, haystack = hay)
  expect_equal(nrow(one), 1L)

  # Region coordinates stay in haystack pixels.
  right <- rpa_find_image(tpl, haystack = hay, region = c(150, 100, 150, 100), all = TRUE)
  expect_equal(nrow(right), 1L)
  expect_equal(c(right$x, right$y), c(200L, 120L))

  # A template bigger than the region cannot match.
  small <- rpa_find_image(tpl, haystack = hay, region = c(0, 0, 30, 20))
  expect_equal(nrow(small), 0L)
})

test_that("bad templates and arguments fail with clear errors", {
  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  hay <- write_gray_bmp(file.path(dir, "hay.bmp"), noise_image(100L, 80L))
  flat <- write_gray_bmp(file.path(dir, "flat.bmp"), matrix(200, 20L, 30L))
  expect_error(rpa_find_image(flat, haystack = hay), "no contrast")
  expect_error(rpa_find_image(file.path(dir, "nope.png"), haystack = hay), "does not exist")
  expect_error(rpa_find_image(dir, haystack = hay), "does not exist")
  expect_error(rpa_find_image(hay, haystack = hay, threshold = 1.5), "threshold")
  expect_error(rpa_find_image(hay, haystack = hay, region = c(0, 0, -1, 5)), "region")
  expect_error(rpa_find_image(hay, haystack = hay, all = NA), "all")
  junk <- file.path(dir, "junk.bmp")
  writeBin(charToRaw("BMnot really an image"), junk)
  expect_error(rpa_find_image(junk, haystack = hay), "Cannot read template")
  expect_error(rpa_click_image(hay, offset = 3), "offset")
  expect_error(rpa_screenshot(region = c(0, 0, 0, 10)), "region")
  expect_error(rpa_screenshot(target = "0x1", region = c(0, 0, 10, 10)), "either")
})

test_that("PNG haystacks are read through the Windows Imaging Component", {
  skip_on_os(c("mac", "linux", "solaris"))
  skip_if_not(isTRUE(capabilities("png")))
  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  img <- noise_image(200L, 150L, seed = 11L)
  png_path <- file.path(dir, "hay.png")
  grDevices::png(png_path, width = 200L, height = 150L)
  graphics::par(mar = c(0, 0, 0, 0))
  graphics::plot.new()
  graphics::plot.window(c(0, 1), c(0, 1), xaxs = "i", yaxs = "i")
  graphics::rasterImage(grDevices::as.raster(img / 255), 0, 0, 1, 1, interpolate = FALSE)
  grDevices::dev.off()
  tpl <- write_gray_bmp(file.path(dir, "t.bmp"), img[41:80, 61:110])
  m <- rpa_find_image(tpl, haystack = png_path, threshold = 0.85)
  expect_equal(nrow(m), 1L)
  expect_lte(abs(m$x - 60L), 1L)
  expect_lte(abs(m$y - 40L), 1L)
})

image_events <- function(img_path, x = 500L, y = 300L, left = 460L, top = 280L) {
  data.frame(
    kind = c("mouse_down", "mouse_up"),
    timestamp_ms = c(1000, 1080),
    x = c(x, x), y = c(y, y),
    button = c("left", "left"),
    win_title = c("Citrix Viewer", "Citrix Viewer"),
    win_class = c("CtxICADisp", "CtxICADisp"),
    win_hwnd = c("0x10", "0x10"),
    win_pid = c(4321L, 4321L),
    win_left = c(0L, 0L), win_top = c(0L, 0L),
    win_right = c(1280L, 1280L), win_bottom = c(800L, 800L),
    el_name = c("", ""), el_automation_id = c("", ""),
    el_control_type = c("Pane", "Pane"), el_class_name = c("", ""),
    img_path = c(img_path, ""),
    img_left = c(left, 0L), img_top = c(top, 0L),
    img_w = c(80L, 0L), img_h = c(40L, 0L),
    stringsAsFactors = FALSE
  )
}

test_that("a click with no usable selector replays by image when a patch was saved", {
  rec <- rpa_record_emit(image_events("C:/rec/click_0001.bmp"), ignore_self = FALSE)
  expect_true("image_click" %in% rec$flow$action)
  i <- which(rec$flow$action == "image_click")
  expect_equal(rec$flow$target[[i]]$image, "C:/rec/click_0001.bmp")
  expect_true(any(grepl("image click_0001.bmp", format(rec$flow), fixed = TRUE)))
  script <- paste(rec$script, collapse = "\n")
  expect_match(script, 'rpa_click_image("C:/rec/click_0001.bmp")', fixed = TRUE)
  expect_no_match(script, "rpa_mouse_click", fixed = TRUE)
  expect_silent(parse(text = rec$script))

  # Patch clipped at a screen edge: the click is off-centre, so an offset is emitted.
  clipped <- rpa_record_emit(image_events("C:/rec/click_0002.bmp", x = 5L, y = 300L, left = 0L), ignore_self = FALSE)
  expect_match(paste(clipped$script, collapse = "\n"), "offset = c(-35, 0)", fixed = TRUE)

  # Without a patch the coordinate fallback stays.
  plain <- rpa_record_emit(image_events(""), ignore_self = FALSE)
  expect_false("image_click" %in% plain$flow$action)
  expect_match(paste(plain$script, collapse = "\n"), "rpa_mouse_click", fixed = TRUE)
})

test_that("hand-written image_click steps and pruning of unused patches", {
  f <- rpa_flow(data.frame(
    engine = c("desktop", "desktop"),
    action = c("image_click", "type"),
    target = c("ok.png", "Search"),
    value = c(NA, "hello"),
    stringsAsFactors = FALSE
  ))
  expect_equal(f$target[[1]], list(image = "ok.png"))
  code <- rpa_flow_emit(f)
  expect_match(paste(code, collapse = "\n"), 'rpa_click_image("ok.png")', fixed = TRUE)

  dir <- tempfile("winrpa_img_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  used <- file.path(dir, "click_0001.bmp")
  unused <- file.path(dir, "click_0002.bmp")
  file.create(c(used, unused))
  flow <- rpa_flow(data.frame(engine = "desktop", action = "image_click", target = used, stringsAsFactors = FALSE))
  dropped <- winrpa:::prune_click_images(data.frame(img_path = c(used, unused, "")), flow)
  expect_equal(dropped, unused)
  expect_true(file.exists(used))
  expect_false(file.exists(unused))
})
