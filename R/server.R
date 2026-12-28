.ox_env <- new.env(parent = emptyenv())

.ox_asset_root <- function() {
  system.file("ooxml-dist", package = "oxview")
}

.ox_pdfjs_root <- function() {
  system.file("pdfjs-dist", package = "oxview")
}

.ox_template_root <- function() {
  system.file("templates", package = "oxview")
}

.ox_mime_for_ext <- function(ext) {
  ext <- tolower(ext)
  switch(ext,
    html = "text/html; charset=utf-8",
    js   = "application/javascript",
    mjs  = "application/javascript",
    wasm = "application/wasm",
    xlsx = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    xlsm = "application/vnd.ms-excel.sheet.macroEnabled.12",
    docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    pptx = "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    pdf = "application/pdf",
    json = "application/json",
    woff = "font/woff",
    woff2 = "font/woff2",
    "application/octet-stream"
  )
}

## The help server reads these elements by position, not by name.
.ox_response <- function(payload, type, status) {
  csp <- .ox_csp_header()
  list(
    payload = payload,
    "content-type" = type,
    headers = c(
      paste0(names(csp), ": ", unlist(csp)),
      "X-Content-Type-Options: nosniff",
      "Referrer-Policy: no-referrer",
      "Cache-Control: no-store"
    ),
    "status code" = status
  )
}

.ox_csp_header <- function() {
  # No network egress beyond this local server: blocks any outbound
  # fetch/XHR/image/font/script/worker request the bundled JS/WASM could
  # attempt, enforced by the browser regardless of what that code contains.
  # A frame would not inherit this policy, so there are none. frame-ancestors is
  # omitted, it can interfere with how an IDE's viewer pane embeds the page.
  list("Content-Security-Policy" = paste(
    "default-src 'self';",
    "script-src 'self' 'wasm-unsafe-eval';",
    "style-src 'self' 'unsafe-inline';",
    "img-src 'self' data: blob:;",
    "font-src 'self' data:;",
    "connect-src 'self' blob:;",
    "worker-src 'self' blob:;",
    "frame-src 'none';",
    "object-src 'none';",
    "base-uri 'none';",
    "form-action 'none'"
  ))
}

## Resolve a request path underneath `root`, or NULL if it would escape.
## PATH_INFO arrives percent-decoded, so "..", backslashes and NUL all have to
## be handled here rather than trusted to the client: a browser normalises
## these away before sending, but the server is reachable by any local process
## that finds the port. normalizePath() also resolves symlinks, so a link
## planted inside the session directory cannot point out of it either.
.ox_confine <- function(root, rel) {
  if (is.null(rel) || !nzchar(rel)) return(NULL)
  ## R strings cannot carry an embedded NUL, so "..", backslashes and the
  ## normalized-prefix test below are the whole guard.
  if (grepl("\\.\\.", rel) || grepl("\\\\", rel)) return(NULL)
  root_norm <- normalizePath(root, winslash = "/", mustWork = FALSE)
  path_norm <- normalizePath(file.path(root, rel), winslash = "/", mustWork = FALSE)
  if (!startsWith(path_norm, paste0(root_norm, "/"))) return(NULL)
  path_norm
}

.ox_handler <- function(path, query = NULL, body = NULL, headers = NULL) {
  ## A web page can point its own host name at 127.0.0.1 (DNS rebinding), the
  ## request then carries that name. RStudio Server sits behind a proxy
  if (!is.null(headers) && Sys.getenv("RSTUDIO_PROGRAM_MODE") != "server") {
    lines <- strsplit(rawToChar(headers), "\n", fixed = TRUE)[[1L]]
    host <- lines[startsWith(tolower(lines), "host:")]
    name <- strsplit(trimws(substring(host, 6L)), ":", fixed = TRUE)
    if (length(name) != 1L || !tolower(name[[1L]][1L]) %in% c("127.0.0.1", "localhost")) {
      return(.ox_response("Forbidden", "text/plain", 403L))
    }
  }

  rel <- sub("^/custom/oxview/", "", path)
  local_path <- NULL
  if (startsWith(rel, "assets/")) {
    local_path <- .ox_confine(.ox_asset_root(), sub("^assets/", "", rel))
  } else if (startsWith(rel, "pdfjs/")) {
    local_path <- .ox_confine(.ox_pdfjs_root(), sub("^pdfjs/", "", rel))
  } else if (startsWith(rel, "session/")) {
    local_path <- .ox_confine(file.path(.ox_env$session_root, "session"), sub("^session/", "", rel))
  } else {
    return(.ox_response("Not found", "text/plain", 404L))
  }
  if (is.null(local_path)) {
    return(.ox_response("Forbidden", "text/plain", 403L))
  }
  if (!file.exists(local_path) || dir.exists(local_path)) {
    return(.ox_response("Not found", "text/plain", 404L))
  }
  .ox_response(
    readBin(local_path, "raw", file.size(local_path)),
    .ox_mime_for_ext(tools::file_ext(local_path)),
    200L
  )
}

#' Start (or reuse) the local oxview preview server
#'
#' Registers oxview with the help server which ships with R and starts that
#' server if it is not running yet. Called automatically by \code{ox_view_*()}.
#' @return The port of the server, invisibly.
#' @export
ox_start_server <- function() {
  ## The handler environment is not exported by 'tools', it is the same one
  ## which R uses for its own dynamic help applications.
  handlers <- get(".httpd.handlers.env", envir = asNamespace("tools"))
  handlers[["oxview"]] <- .ox_handler

  if (is.null(.ox_env$session_root) || !dir.exists(.ox_env$session_root)) {
    .ox_env$session_root <- tempfile("oxview_sessions_")
    dir.create(.ox_env$session_root, recursive = TRUE)
  }

  port <- suppressMessages(tools::startDynamicHelp(NA))
  if (port <= 0L) {
    stop("Could not start the R help server, which oxview uses for previews.", call. = FALSE)
  }
  .ox_env$port <- port
  invisible(port)
}

#' Stop serving oxview previews
#'
#' Removes oxview from the R help server. The help server itself keeps running.
#' @export
ox_stop_server <- function() {
  handlers <- get(".httpd.handlers.env", envir = asNamespace("tools"))
  if (exists("oxview", envir = handlers, inherits = FALSE)) {
    rm("oxview", envir = handlers)
  }
  .ox_env$port <- NULL
  invisible(NULL)
}

.ox_new_session_dir <- function() {
  id <- paste0(
    format(Sys.time(), "%Y%m%d%H%M%S"), "_",
    basename(tempfile("")), basename(tempfile(""))
  )
  dir <- file.path(.ox_env$session_root, "session", id)
  dir.create(dir, recursive = TRUE)
  list(id = id, dir = dir)
}
