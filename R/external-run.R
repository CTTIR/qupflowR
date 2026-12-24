#' Run a pinned external method in an isolated process
#'
#' Execute an explicitly trusted method without rewriting its script or
#' analytical settings. This compatibility boundary does not use the live
#' Java bridge and does not imply support for a different QuPath version.
#' No program starts until trust and all file hashes have been checked.
#'
#' @param program Absolute path to the executable, also included in `pins`.
#' @param args Character argument vector. Literal `{{workspace}}` tokens
#'   expand to the new output directory; no shell interprets arguments.
#' @param pins Data frame with `path` and `sha256` character columns. Pin the
#'   executable and every script, model, runtime and input used by the method.
#'   Pins must resolve to regular files. Hashes are checked before and after
#'   execution. The function cannot infer
#'   undeclared transitive dependencies of an arbitrary executable.
#' @param outputs Non-empty vector of relative output file paths. Files must
#'   be non-empty, resolve inside the workspace and identify distinct files.
#'   Run receipts and logs cannot serve as outputs, even through links.
#'   Their reserved names are `run.json`, `stdout.log` and `stderr.log`.
#'   Presence does not validate analytical content: the pinned method must
#'   perform its own semantic validation before returning successfully.
#' @param workspace A new, not-yet-existing directory in an existing parent.
#'   It is retained on both success and failure, with logs and a run receipt.
#' @param timeout Finite positive time limit in seconds.
#' @param trust Exactly `TRUE` to authorise execution of the pinned code.
#'   Hash integrity is not a substitute for deciding to trust that code.
#' @param env Named character vector of additional environment variables.
#'   Home, display, temporary-directory and Java-option overrides are forbidden.
#'   Do not supply secrets: the full explicit child environment is recorded.
#' @return A list with `status = "execution_complete"`, command, pinned file
#'   and output hashes, process exit status, timestamps and workspace. This
#'   proves execution and output presence, not scientific reproduction,
#'   successful project saving or semantic validity of the outputs.
#' @details The child receives a stripped environment, private home/XDG/Java
#'   preference and temporary directories, no display, and a bounded timeout.
#'   Private temporary directories are removed after the child exits. This is
#'   process hygiene, not a sandbox for malicious trusted code. Only processes
#'   started by this call are cleaned up. Existing output directories are never
#'   reused. No downloads, dependency installation or silent runtime upgrade
#'   occur. A non-zero exit or missing output never counts as completion.
#'   The initial execution profile supports Linux only; other platforms fail
#'   before creating a workspace. In particular, no Windows atomic-replacement
#'   or process clean-up behaviour is claimed without platform qualification.
#' @export
#' @examples
#' # Configure executable, script/model/input SHA-256 pins and output paths
#' # before explicitly authorising a method with trust = TRUE. Without that
#' # decision nothing is validated, created or started, on every platform:
#' cnd <- tryCatch(
#'   qp_run_external(
#'     program = "/usr/bin/true", args = character(), pins = data.frame(),
#'     outputs = "result.txt", workspace = file.path(tempdir(), "qp-run")
#'   ),
#'   qp_error = function(e) e
#' )
#' qp_condition_code(cnd)
#' dir.exists(file.path(tempdir(), "qp-run"))
qp_run_external <- function(program, args, pins, outputs, workspace,
                            timeout = 600, trust = FALSE,
                            env = character()) {
  call <- environment()
  if (!identical(trust, TRUE)) qp_abort("TRUST_REQUIRED", call = call)
  if (!identical(ext_system(), "Linux")) {
    qp_abort("RUNTIME_UNAVAILABLE", details = list(supported_system = "Linux"),
             call = call)
  }
  qp_check_installed(c("digest", "processx", "fs"), "external method execution",
                     call = call)
  spec <- ext_validate(program, args, pins, outputs, workspace, timeout, env,
                       call = call)
  ext_check_pins(spec$pins, call)
  if (!dir.create(spec$workspace, mode = "0700", showWarnings = FALSE)) {
    ext_invalid("workspace", "new_workspace", call)
  }
  private <- tempfile("qpx-")
  ext_mkdir(private, call)
  on.exit(unlink(private, recursive = TRUE), add = TRUE)
  child_env <- ext_environment(private, env, call)
  command_args <- gsub("{{workspace}}", spec$workspace, args, fixed = TRUE)
  record <- list(
    schema_version = "1", status = "running", program = spec$program,
    args = command_args, pins = spec$pins, environment = as.list(child_env),
    workspace = spec$workspace, started = ext_time(), timeout = timeout
  )
  ext_receipt(record, call)
  result <- tryCatch(processx::run(
    spec$program, command_args,
    wd = spec$workspace, env = child_env,
    timeout = timeout, error_on_status = FALSE, cleanup_tree = TRUE,
    stdout = file.path(spec$workspace, "stdout.log"),
    stderr = file.path(spec$workspace, "stderr.log")
  ), error = function(e) {
    record$status <- "process_error"
    record$finished <- ext_time()
    ext_receipt(record, call)
    qp_abort("RUNTIME_UNAVAILABLE", parent = e, call = call)
  })
  record$exit_status <- result$status
  record$finished <- ext_time()
  if (!identical(result$status, 0L) || isTRUE(result$timeout)) {
    record$status <- if (isTRUE(result$timeout)) "timeout" else "failed"
    ext_receipt(record, call)
    qp_abort("RUNTIME_UNAVAILABLE", details = list(status = record$status),
             call = call)
  }
  tryCatch(
    {
      ext_check_pins(spec$pins, call)
      record$outputs <- ext_outputs(outputs, spec$workspace, call)
    },
    qp_error = function(e) {
      record$status <- "validation_failed"
      ext_receipt(record, call)
      qp_abort(e$code, parent = e, call = call)
    }
  )
  record$status <- "execution_complete"
  ext_receipt(record, call)
  record
}

# `expected` names a catalogue key below "expect.external_", so the message is
# shown in the language chosen by the option qupflowR.language.
ext_invalid <- function(arg, expected, call = parent.frame()) {
  qp_abort(
    "INVALID_ARGUMENT",
    arg = arg,
    expected = qp_msg(paste0("expect.external_", expected)),
    details = list(argument = arg),
    call = call
  )
}

ext_strings <- function(x, empty = FALSE) {
  is.character(x) && is.null(dim(x)) && !anyNA(x) &&
    (empty || length(x) > 0L) && all(nzchar(x))
}

ext_validate <- function(program, args, pins, outputs, workspace,
                         timeout, env, call = parent.frame()) {
  if (!ext_strings(program) || length(program) != 1L ||
        !grepl("^(/|[A-Za-z]:[/\\])", program) ||
        !isTRUE(ext_regular(program))) {
    ext_invalid("program", "executable", call)
  }
  program <- normalizePath(program, winslash = "/", mustWork = TRUE)
  if (!ext_strings(args, empty = TRUE)) {
    ext_invalid("args", "arguments", call)
  }
  if (!is.data.frame(pins) || !all(c("path", "sha256") %in% names(pins)) ||
        !ext_strings(pins$path) || !ext_strings(pins$sha256) ||
        any(!grepl("^[a-f0-9]{64}$", pins$sha256)) ||
        any(!ext_regular(pins$path))) {
    ext_invalid("pins", "pin_files", call)
  }
  pins <- pins[, c("path", "sha256"), drop = FALSE]
  pins$path <- normalizePath(pins$path, winslash = "/", mustWork = TRUE)
  if (anyDuplicated(pins$path) || !program %in% pins$path) {
    ext_invalid("pins", "pin_unique", call)
  }
  ext_output_names(outputs, call)
  if (!ext_strings(workspace) || length(workspace) != 1L ||
        file.exists(workspace) || !dir.exists(dirname(workspace)) ||
        basename(workspace) %in% c(".", "..")) {
    ext_invalid("workspace", "new_workspace", call)
  }
  workspace <- file.path(
    normalizePath(dirname(workspace), winslash = "/"),
    basename(workspace)
  )
  if (!is.numeric(timeout) || is.complex(timeout) || length(timeout) != 1L ||
        !is.finite(timeout) || timeout <= 0) {
    ext_invalid("timeout", "timeout", call)
  }
  reserved <- c(
    "PATH", "LANG", "HOME", "DISPLAY", "WAYLAND_DISPLAY",
    "TMPDIR", "TMP", "TEMP",
    "JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS"
  )
  valid_names <- TRUE
  if (length(env)) {
    valid_names <- !is.null(names(env)) && !anyNA(names(env)) &&
      all(grepl("^[A-Za-z_][A-Za-z0-9_]*$", names(env))) &&
      !anyDuplicated(names(env)) && !any(names(env) %in% reserved) &&
      !any(startsWith(names(env), "XDG_"))
  }
  if (!is.character(env) || anyNA(env) || !valid_names) {
    ext_invalid("env", "environment", call)
  }
  list(program = program, pins = pins, workspace = workspace)
}

ext_regular <- function(paths) {
  as.character(fs::file_info(paths, follow = TRUE, fail = FALSE)$type) %in%
    "file"
}

ext_check_pins <- function(pins, call = parent.frame()) {
  for (i in seq_len(nrow(pins))) {
    observed <- if (isTRUE(ext_regular(pins$path[i]))) {
      digest::digest(file = pins$path[i], algo = "sha256")
    } else {
      NA_character_
    }
    if (!identical(observed, pins$sha256[i])) {
      qp_abort("INPUT_MISMATCH", details = list(pin_index = i), call = call)
    }
  }
}

ext_environment <- function(private, env, call = parent.frame()) {
  dirs <- file.path(private, c(
    "home", "config", "cache", "data", "state",
    "tmp", "prefs"
  ))
  for (dir in dirs) ext_mkdir(dir, call)
  java <- paste0(
    c(
      "-Duser.home=", "-Djava.util.prefs.userRoot=",
      "-Djava.io.tmpdir=", "-Djna.tmpdir="
    ),
    ext_java_quote(dirs[c(1L, 7L, 6L, 6L)])
  )
  c(
    PATH = Sys.getenv("PATH"), LANG = "C.UTF-8", HOME = dirs[1L],
    XDG_CONFIG_HOME = dirs[2L], XDG_CACHE_HOME = dirs[3L],
    XDG_DATA_HOME = dirs[4L], XDG_STATE_HOME = dirs[5L],
    TMPDIR = dirs[6L], TMP = dirs[6L], TEMP = dirs[6L],
    JAVA_TOOL_OPTIONS = paste(c(
      "-Djava.awt.headless=true", "-Dprism.order=sw",
      java
    ), collapse = " "), env
  )
}

ext_reserved <- c("stdout.log", "stderr.log", "run.json")

ext_output_names <- function(outputs, call) {
  if (!ext_strings(outputs) || anyDuplicated(outputs) ||
        any(grepl("//|/$", outputs)) ||
        any(grepl("(^/|^[A-Za-z]:|\\\\|(^|/)\\.\\.?(/|$))", outputs)) ||
        any(sub("/.*", "", outputs) %in% ext_reserved)) {
    ext_invalid("outputs", "outputs", call)
  }
  invisible(NULL)
}

ext_outputs <- function(outputs, workspace, call = parent.frame()) {
  paths <- file.path(workspace, outputs)
  if (!ext_workspace_safe(workspace)) qp_abort("OUTPUT_INVALID", call = call)
  real <- normalizePath(paths, winslash = "/", mustWork = FALSE)
  # Resolve aliases by file identity. A link to run.json would otherwise
  # receive a stale digest when the final receipt replaces the running one.
  reserved <- file.path(workspace, ext_reserved)
  files <- fs::file_info(c(reserved, paths), follow = TRUE, fail = FALSE)
  out <- length(reserved) + seq_along(paths)
  aliases <- duplicated(data.frame(
    device = files$device_id, inode = files$inode
  ))
  size <- as.double(files$size[out])
  if (!all(as.character(files$type[out]) %in% "file") ||
        any(!startsWith(real, paste0(workspace, "/"))) ||
        any(aliases[out]) || any(!is.finite(size) | size <= 0)) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  data.frame(
    path = outputs, bytes = size,
    sha256 = vapply(paths, function(p) {
      digest::digest(file = p, algo = "sha256")
    }, character(1), USE.NAMES = FALSE)
  )
}

ext_time <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")

ext_workspace_safe <- function(workspace) {
  dir.exists(workspace) && !nzchar(Sys.readlink(workspace))
}

ext_receipt <- function(record, call = parent.frame()) {
  if (!ext_workspace_safe(record$workspace)) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  target <- file.path(record$workspace, "run.json")
  temp <- tempfile(".run-receipt-", tmpdir = record$workspace)
  # Exclusive creation never follows an existing link or truncates a file.
  # A unique sibling also avoids a child-created run.json.partial path.
  connection <- tryCatch(file(temp, open = "wx", encoding = "UTF-8"),
    error = function(e) qp_abort("OUTPUT_INVALID", parent = e, call = call)
  )
  on.exit(unlink(temp), add = TRUE)
  tryCatch({
    jsonlite::write_json(record, connection,
      auto_unbox = TRUE, pretty = TRUE,
      dataframe = "rows", null = "null"
    )
  }, finally = close(connection))
  if (!ext_workspace_safe(record$workspace) ||
        !suppressWarnings(file.rename(temp, target))) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  invisible(record)
}

ext_system <- function() unname(Sys.info()[["sysname"]])

ext_mkdir <- function(path, call = parent.frame()) {
  if (!dir.create(path, mode = "0700", showWarnings = FALSE)) {
    qp_abort("RUNTIME_UNAVAILABLE",
             details = list(reason = "private_directory_creation_failed"),
             call = call)
  }
  invisible(path)
}

ext_java_quote <- function(value) {
  paste0('"', gsub('"', "\"'\"'\"", value, fixed = TRUE), '"')
}

#' Verify retained outputs of an external method
#'
#' Verify an independently pinned receipt from [qp_run_external()] and
#' all files declared by the caller. This read-only check supports a
#' relocated copy of a completed Linux run. It never starts the method.
#'
#' @param workspace Existing output directory containing `run.json`.
#' @param receipt_sha256 Lower-case SHA-256 of `run.json` recorded separately
#'   when the original run was accepted. Computing this value from the copy
#'   being checked cannot establish the provenance of that copy.
#' @param outputs Complete character vector of expected relative output paths.
#'   Order is immaterial. Undeclared diagnostic files are ignored.
#' @return Invisible `TRUE` if a completed schema version 1 receipt with
#'   exit status zero matches the supplied digest, output names, byte
#'   counts and file hashes. Otherwise an error of class `qp_error`.
#' @details This check uses the optional packages digest and fs. It checks
#'   file integrity on Linux. It does not recheck original input pins,
#'   process logs or analytical validity. Temporary input files can therefore
#'   be removed after the original execution.
#' @export
#' @examples
#' # A missing workspace is rejected without creating any files.
#' workspace <- tempfile()
#' tryCatch(
#'   qp_verify_external_outputs(workspace, strrep("0", 64), "result.txt"),
#'   qp_error = function(e) FALSE
#' )
qp_verify_external_outputs <- function(workspace, receipt_sha256, outputs) {
  call <- environment()
  if (!identical(ext_system(), "Linux")) {
    qp_abort("RUNTIME_UNAVAILABLE", details = list(supported_system = "Linux"),
             call = call)
  }
  if (!ext_strings(workspace) || length(workspace) != 1L ||
        !ext_workspace_safe(workspace)) {
    ext_invalid("workspace", "existing_workspace", call)
  }
  if (!ext_strings(receipt_sha256) || length(receipt_sha256) != 1L ||
        !grepl("^[0-9a-f]{64}$", receipt_sha256)) {
    ext_invalid("receipt_sha256", "receipt_hash", call)
  }
  ext_output_names(outputs, call)
  qp_check_installed(c("digest", "fs"), "external output verification",
                     call = call)
  workspace <- normalizePath(workspace, winslash = "/", mustWork = TRUE)
  path <- file.path(workspace, "run.json")
  if (!ext_regular(path) || nzchar(Sys.readlink(path))) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  # Check and decode the same bytes, even if the file is replaced.
  raw <- tryCatch(readBin(path, "raw", n = file.size(path)),
    error = function(e) qp_abort("OUTPUT_INVALID", parent = e, call = call)
  )
  if (!identical(digest::digest(raw, algo = "sha256", serialize = FALSE),
                 unname(receipt_sha256))) {
    qp_abort("INPUT_MISMATCH", call = call)
  }
  record <- tryCatch(jsonlite::parse_json(rawToChar(raw)),
    error = function(e) qp_abort("OUTPUT_INVALID", parent = e, call = call)
  )
  if (!is.list(record) || anyDuplicated(names(record)) ||
        !identical(record[["schema_version"]], "1") ||
        !identical(record[["status"]], "execution_complete") ||
        !identical(record[["exit_status"]], 0L)) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  entries <- record[["outputs"]]
  if (!is.list(entries) || !is.null(names(entries)) ||
        length(entries) != length(outputs)) {
    qp_abort("OUTPUT_INVALID", call = call)
  }
  files <- ext_outputs(outputs, workspace, call)
  indices <- vapply(entries, function(entry) {
    if (!is.list(entry) || anyDuplicated(names(entry)) ||
          !ext_strings(entry[["path"]]) || length(entry[["path"]]) != 1L) {
      qp_abort("OUTPUT_INVALID", call = call)
    }
    i <- match(entry[["path"]], files$path)
    bytes <- entry[["bytes"]]
    if (is.na(i) || !is.numeric(bytes) || length(bytes) != 1L ||
          !isTRUE(bytes == files$bytes[i]) ||
          !identical(entry[["sha256"]], files$sha256[i])) {
      qp_abort("OUTPUT_INVALID", call = call)
    }
    i
  }, integer(1))
  if (anyDuplicated(indices)) qp_abort("OUTPUT_INVALID", call = call)
  invisible(TRUE)
}
