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
    encoded <- jsonlite::toJSON(x, auto_unbox = TRUE, digits = NA, na = "null", null = "null")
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
           schema = "hsi-registration-v1", n = 1L, details = list(reason = reason))
}

#' @rdname qp_hsi_validate
#' @export
qp_hsi_mask <- function(mask, record, expected, inverse = FALSE,
                        peer = "r-local", max_pixels = 16000000L) {
  qp_hsi_validate(record, expected, peer)
  if (!is.logical(inverse) || length(inverse) != 1L || is.na(inverse) ||
        !is.matrix(mask) || !typeof(mask) %in% c("integer", "logical") ||
        !is.numeric(max_pixels) || length(max_pixels) != 1L || !is.finite(max_pixels) ||
        max_pixels <= 0 || max_pixels != floor(max_pixels)) hsi_reject("mask")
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
