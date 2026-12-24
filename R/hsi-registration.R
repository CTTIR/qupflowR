#' Validate a local registered HSI exchange or map a lossless mask
#'
#' An explicitly separate R-only capability. Neither the control protocol nor
#' a Java runtime advertises this capability. Unknown peers are refused.
#' Coordinates are zero-based pixel centres. The forward and inverse arrays
#' contain nine row-major integers each. Only exact lattice isometries with
#' the whole native footprint inside the view are supported.
#'
#' @param record A named registration list following the hsi-registration v1
#'   schema. Dimensions are width, height pairs.
#' @param expected Independently retained trusted registration record for the
#'   current image and annotation revision. Never trust a returned record as
#'   its own expected value.
#' @param peer The local R peer identifier.
#' @param mask Logical or integer matrix, rows by columns. NA stays unknown.
#' @param inverse Map a view back into native coordinates.
#' @param max_pixels Positive integer ceiling on each raster allocation.
#' @return Canonical registration JSON or a projected matrix. Pixels outside
#'   the mapped native footprint are unknown. Nonempty return data outside
#'   this footprint is rejected.
#' @export
qp_hsi_validate <- function(record, expected, peer = "r-local") {
  if (!identical(peer, "r-local")) hsi_reject("peer")
  schema <- qp_schema_path("registration", "hsi-registration")
  canonical <- function(x) {
    if (!is.list(x) || anyDuplicated(names(x))) hsi_reject("record")
    # Serialization can round an almost-integer onto a different input.
    # Check every original number, including JSON arrays parsed as lists.
    whole <- function(value) {
      is.numeric(value) && length(value) == 1L && is.finite(value) &&
        value == trunc(value) && abs(value) <= .Machine$integer.max
    }
    for (field in c("slot", "native_dims", "view_dims", "forward", "inverse")) {
      values <- x[[field]]
      if (!length(values) || !all(vapply(values, whole, logical(1)))) {
        hsi_reject("integer")
      }
    }
    encoded <- jsonlite::toJSON(
      x, auto_unbox = TRUE, digits = NA, na = "null", null = "null"
    )
    json <- qp_as_json(as.character(encoded))
    qp_schema_assert(json, schema)
    qp_json_canonical(json)
  }
  doc <- canonical(record)
  if (!identical(doc, canonical(expected))) hsi_reject("revision")
  forward <- matrix(unlist(record$forward), 3L, byrow = TRUE)
  inverse <- matrix(unlist(record$inverse), 3L, byrow = TRUE)
  if (!all(forward[3, ] == c(0, 0, 1)) ||
        !all(crossprod(forward[1:2, 1:2]) == diag(2)) ||
        !all(forward %*% inverse == diag(3))) hsi_reject("transform")
  d <- unlist(record$native_dims)
  v <- unlist(record$view_dims)
  corners <- rbind(c(0, 0, d[1] - 1, d[1] - 1), c(0, d[2] - 1, 0, d[2] - 1), 1)
  xy <- (forward %*% corners)[1:2, ]
  if (any(xy < 0 | xy >= v)) hsi_reject("footprint")
  doc
}

hsi_reject <- function(reason) {
  qp_abort("VALIDATION_FAILED", message_key = "validation.invalid",
           schema = "hsi-registration-v1", n = 1L,
           details = list(reason = reason))
}

#' @rdname qp_hsi_validate
#' @export
qp_hsi_mask <- function(mask, record, expected, inverse = FALSE,
                        peer = "r-local", max_pixels = 16000000L) {
  qp_hsi_validate(record, expected, peer)
  if (!is.logical(inverse) || length(inverse) != 1L || is.na(inverse) ||
        !is.null(dim(inverse)) || !is.null(dim(max_pixels)) ||
        is.object(mask) || !is.matrix(mask) ||
        !typeof(mask) %in% c("integer", "logical") ||
        !is.numeric(max_pixels) || length(max_pixels) != 1L ||
        !is.finite(max_pixels) || max_pixels <= 0 ||
        max_pixels != floor(max_pixels)) hsi_reject("mask")
  d <- rev(as.integer(unlist(record$native_dims)))
  v <- rev(as.integer(unlist(record$view_dims)))
  if (max(prod(v), prod(d)) > min(max_pixels, .Machine$integer.max) ||
        !identical(dim(mask), if (inverse) v else d)) hsi_reject("dimensions")
  m <- matrix(unlist(record$forward), 3L, byrow = TRUE)
  out <- matrix(if (is.integer(mask)) NA_integer_ else NA,
                nrow = if (inverse) d[1] else v[1],
                ncol = if (inverse) d[2] else v[2])
  x <- seq_len(d[2]) - 1
  for (i in seq_len(d[1])) {
    xy <- m %*% rbind(x, i - 1, 1)
    index <- cbind(xy[2, ] + 1, xy[1, ] + 1)
    if (inverse) out[i, ] <- mask[index] else out[index] <- mask[i, ]
  }
  if (inverse && sum(!is.na(out)) != sum(!is.na(mask))) hsi_reject("footprint")
  out
}

#' Exchange exact spectral pixel centres with a view
#'
#' The registration acts on zero-based integer pixel centres. This helper
#' represents the view in continuous image coordinates with its origin at
#' the upper left image edge. A view centre therefore has a half-pixel
#' offset on both axes. Apply the offset after the forward transform, and
#' undo it before the inverse. Never apply this offset to polygon vertices.
#'
#' @inheritParams qp_hsi_validate
#' @param points Numeric matrix with columns `x`, `y` in that order. For a
#'   forward exchange use zero-based native column and row indices. For an
#'   inverse exchange use exact half-integer view centres.
#' @param inverse Return native centres from view coordinates.
#' @return A numeric matrix with columns `x` and `y`, preserving row order.
#'   Off-centre values and points outside the registered footprint fail
#'   without rounding. No Java connection is opened.
#' @seealso [qp_hsi_mask()]
#' @export
qp_hsi_centres <- function(points, record, expected, inverse = FALSE,
                           peer = "r-local") {
  qp_hsi_validate(record, expected, peer)
  if (!is.logical(inverse) || !is.null(dim(inverse)) || length(inverse) != 1L ||
        is.na(inverse) || !is.matrix(points) || is.object(points) ||
        !is.numeric(points) || !identical(colnames(points), c("x", "y")) ||
        !nrow(points) || any(!is.finite(points))) hsi_reject("points")
  dims <- unlist(record$native_dims)
  if (inverse) {
    points <- points - 0.5
    dims <- unlist(record$view_dims)
  }
  if (any(points != trunc(points)) || any(points < 0) ||
        any(t(points) >= dims)) {
    hsi_reject("points")
  }
  transform <- if (inverse) record$inverse else record$forward
  m <- matrix(unlist(transform), 3L, byrow = TRUE)
  mapped <- (m %*% rbind(t(points), 1))[1:2, , drop = FALSE]
  if (inverse) {
    if (any(mapped < 0) || any(mapped >= unlist(record$native_dims))) {
      hsi_reject("footprint")
    }
  } else {
    mapped <- mapped + 0.5
  }
  rownames(mapped) <- c("x", "y")
  t(mapped)
}
