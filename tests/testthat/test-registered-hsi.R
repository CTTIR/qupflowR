test_that("registered masks preserve native pixel identity and unknowns", {
  sha <- strrep("a", 64)
  reg <- list(contract = "hsi-registration-v1", recording_id = "demo",
              frame_id = "f1", slot = 1L, stream = "cube", observation_id = "seed",
              source_sha256 = sha, interpretation_sha256 = sha,
              revision_sha256 = sha, geometry_sha256 = sha,
              transform_revision = "r1", centre = "zero_based", units = "pixel",
              native_dims = c(5L, 3L), view_dims = c(7L, 6L),
              forward = c(1, 0, 1, 0, -1, 4, 0, 0, 1),
              inverse = c(1, 0, -1, 0, -1, 4, 0, 0, 1),
              review = "reviewed", loss = "none")
  x <- matrix(c(1L, NA_integer_, 0L, 1:12), nrow = 3)
  view <- qp_hsi_mask(x, reg, reg)
  expect_identical(dim(view), c(6L, 7L))
  expect_identical(view[5, 2], x[1, 1])
  expect_true(is.na(view[1, 1]))
  expect_identical(qp_hsi_mask(view, reg, reg, inverse = TRUE), x)
  stale <- reg
  stale$slot <- 2L
  expect_error(qp_hsi_mask(x, reg, stale))
  stale <- reg
  stale$forward[3] <- 5
  expect_error(qp_hsi_validate(stale, stale))
  stale <- reg
  stale$frame_id <- "/untrusted/path"
  expect_error(qp_hsi_validate(stale, stale))
  expect_error(qp_hsi_validate(reg, reg, peer = "java"))
})

test_that("a rounded JSON number cannot smuggle a fractional registration", {
  sha <- strrep("a", 64)
  reg <- list(
    contract = "hsi-registration-v1", recording_id = "demo", frame_id = "f1",
    slot = 2L, stream = "cube", observation_id = "seed",
    source_sha256 = sha, interpretation_sha256 = sha, revision_sha256 = sha,
    geometry_sha256 = sha, transform_revision = "r1", centre = "zero_based",
    units = "pixel", native_dims = c(3L, 2L), view_dims = c(4L, 5L),
    forward = c(0, -1, 2, 1, 0, 1, 0, 0, 1),
    inverse = c(0, 1, -1, -1, 0, 2, 0, 0, 1),
    review = "reviewed", loss = "none"
  )
  for (field in c("slot", "native_dims", "view_dims", "forward", "inverse")) {
    changed <- reg
    n <- which(reg[[field]] > 0)[1]
    changed[[field]][n] <- reg[[field]][n] * (1 - .Machine$double.eps)
    expect_error(qp_hsi_validate(changed, reg))
    expect_error(qp_hsi_validate(reg, changed))
  }
  from_json <- jsonlite::fromJSON(jsonlite::toJSON(reg, auto_unbox = TRUE),
                                  simplifyVector = FALSE)
  x <- matrix(c(9L, 0L, NA_integer_, 7L, 2L, 8L), 2)
  view <- qp_hsi_mask(x, from_json, reg)
  expect_identical(view[2:4, 2], x[2, ])
  expect_identical(view[2:4, 3], x[1, ])
  expect_true(all(is.na(view[c(1, 5), ])))
  expect_identical(qp_hsi_mask(view, reg, reg, inverse = TRUE), x)
  view[1, 1] <- 0L
  expect_error(qp_hsi_mask(view, reg, reg, inverse = TRUE))
  expect_error(qp_hsi_mask(x, reg, reg, max_pixels = 19L))
})
