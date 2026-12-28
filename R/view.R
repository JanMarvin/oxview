.ox_get_file <- function(path_or_url, kind = NULL) {
  ## Is this a file or URL (code taken from read.table())
  on.exit(try(close(fl), silent = TRUE), add = TRUE)
  fl <- file(description = path_or_url)
  ## If URL download
  if (inherits(fl, "url")) {
    ## Extension for the downloaded tempfile: prefer the known target kind
    ## (the caller already knows this is "docx"/"xlsx"/"pptx" - far more
    ## reliable than parsing it back out of the URL, which only works when
    ## the URL happens to end in the real extension).
    ext <- if (!is.null(kind)) kind else tools::file_ext(sub("[?#].*$", "", path_or_url))
    tmp <- tempfile(fileext = if (nzchar(ext)) paste0(".", ext) else "")
    utils::download.file(url = path_or_url, destfile = tmp, cacheOK = FALSE, mode = "wb", quiet = TRUE)
    if (!file.exists(tmp) || file.info(tmp)$size == 0) {
      stop("Download appeared to succeed but produced no file (or an empty file) at ",
           tmp, ". URL: ", path_or_url, call. = FALSE)
    }
    path_or_url <- tmp
  }
  path_or_url
}

.ox_resolve_source <- function(x, kind, allow_workbook = FALSE) {
  if (allow_workbook && inherits(x, "wbWorkbook")) {
    tmp <- tempfile(fileext = ".xlsx")
    x$clone()$save(tmp, flush = FALSE)
    return(normalizePath(tmp, mustWork = TRUE))
  }
  if (is.character(x) && length(x) == 1) {
    resolved <- .ox_get_file(x, kind = kind)
    if (!file.exists(resolved)) {
      stop("`x` did not resolve to an existing file (checked as a local path and as a URL).",
           call. = FALSE)
    }
    return(normalizePath(resolved, mustWork = TRUE))
  }
  msg <- "`x` must be a path or URL to a file"
  if (allow_workbook) msg <- paste0(msg, ", or an openxlsx2 wbWorkbook object")
  stop(msg, ".", call. = FALSE)
}

.ox_query_string <- function(params) {
  params <- params[!vapply(params, is.null, logical(1))]
  if (length(params) == 0) return("")
  pairs <- vapply(names(params), function(n) {
    paste0(utils::URLencode(n, reserved = TRUE), "=",
           utils::URLencode(as.character(params[[n]]), reserved = TRUE))
  }, character(1))
  paste0("?", paste(pairs, collapse = "&"))
}

.ox_build_session <- function(x, kind, template, allow_workbook = FALSE, debug = FALSE,
                               extra_params = list(), as_file = FALSE) {
  src_path <- .ox_resolve_source(x, kind = kind, allow_workbook = allow_workbook)

  ox_start_server()
  sess <- .ox_new_session_dir()

  file.copy(src_path, file.path(sess$dir, paste0("workbook.", kind)), overwrite = TRUE)
  file.copy(file.path(.ox_template_root(), paste0(template, ".html")),
            file.path(sess$dir, "index.html"), overwrite = TRUE)
  file.copy(file.path(.ox_template_root(), paste0(template, ".js")),
            file.path(sess$dir, "viewer.js"), overwrite = TRUE)

  ## Helper modules the templates import by relative path: ox_tables.js
  ## (docx/pptx/pdf table-to-TSV copy), ox_media.js (chart/image/shape copy),
  ## ox_find.js (xlsx Excel-style find), ox_outline.js (navigation sidebar)
  ## and ox_compat.js (notice in browsers which are too old).
  ## Copied unconditionally - they are small, and this keeps the list in one
  ## place rather than tied to which template was picked.
  for (helper in c("ox_compat.js", "ox_tables.js", "ox_media.js", "ox_find.js", "ox_outline.js")) {
    src <- file.path(.ox_template_root(), helper)
    if (file.exists(src)) file.copy(src, file.path(sess$dir, helper), overwrite = TRUE)
  }

  url <- sprintf("http://127.0.0.1:%d/custom/oxview/session/%s/index.html", .ox_env$port, sess$id)
  if (isTRUE(debug)) extra_params$debug <- 1
  url <- paste0(url, .ox_query_string(extra_params))

  if (as_file) {
    for (lib in c("assets", "pdfjs")) {
      to <- file.path(.ox_env$session_root, lib)
      if (!dir.exists(to)) {
        from <- if (lib == "assets") .ox_asset_root() else .ox_pdfjs_root()
        dir.create(to)
        file.copy(list.files(from, full.names = TRUE), to, recursive = TRUE)
      }
    }
    writeLines(
      sprintf("window.oxConfig = {query: \"%s\"};", .ox_query_string(extra_params)),
      file.path(sess$dir, "config.js")
    )
    url <- file.path(sess$dir, "index.html")
    html <- readLines(url, warn = FALSE, encoding = "UTF-8")
    csp <- .ox_csp_header()
    meta <- sprintf("<meta http-equiv=\"Content-Security-Policy\" content=\"%s\">", csp[[1L]])
    html <- sub("<head>", paste0("<head>\n", meta), html, fixed = TRUE)
    html <- sub("<script type=\"module\"", "<script src=\"./config.js\"></script>\n<script type=\"module\"", html, fixed = TRUE)
    writeLines(html, url, useBytes = TRUE)
  }

  list(session = sess, url = url)
}

.ox_view <- function(x, kind, template, allow_workbook = FALSE, interactive = NA, browser = FALSE,
                      debug = FALSE, extra_params = list()) {
  if (identical(R.version$os, "emscripten")) {
    if (isFALSE(interactive)) return(invisible(x))
    src_path <- .ox_resolve_source(x, kind = kind, allow_workbook = allow_workbook)
    if (isTRUE(debug)) extra_params$debug <- 1
    page <- .ox_standalone(src_path, kind = kind, template = template,
                           query = .ox_query_string(extra_params))
    viewer_fn <- getOption("viewer")
    if (is.null(viewer_fn)) return(page)
    html_file <- tempfile(fileext = ".html")
    writeLines(page$html, html_file, useBytes = TRUE)
    viewer_fn(html_file)
    return(invisible(x))
  }

  if (is.na(interactive)) interactive <- interactive()
  if (!isTRUE(interactive)) {
    warning("will not open file when not interactive", call. = FALSE)
    return(invisible(x))
  }

  viewer_fn <- if (!browser) getOption("viewer") else NULL
  ## RStudio Desktop asks for httpuv when its viewer is given a local address,
  ## so there the preview is passed as a file which RStudio serves itself.
  as_file <- !is.null(viewer_fn) && identical(Sys.getenv("RSTUDIO_PROGRAM_MODE"), "desktop")

  built <- .ox_build_session(x, kind = kind, template = template,
                              allow_workbook = allow_workbook, debug = debug,
                              extra_params = extra_params, as_file = as_file)

  if (!is.null(viewer_fn)) {
    viewer_fn(built$url)
  } else {
    utils::browseURL(built$url)
  }

  invisible(x)
}

#' Preview an .xlsx / .xlsm file or openxlsx2 workbook
#'
#' Opens a live spreadsheet preview (RStudio Viewer pane, or the default
#' browser with \code{browser = TRUE}) with a formula bar, cell reference
#' box, sheet-name search, and a status bar showing count/sum/average for
#' the current selection.
#'
#' @param x Path to an existing .xlsx/.xlsm file, or an openxlsx2
#'   \code{wbWorkbook} object.
#' @param sheet Sheet to open initially: a sheet name, or a 1-based index.
#'   If \code{NULL} (the default) and \code{x} is a \code{wbWorkbook}, the
#'   workbook's current sheet is used automatically via openxlsx2's private
#'   \code{current_sheet}/\code{get_sheet_index} R6 fields - this reaches
#'   into another package's undocumented internals (there's no public
#'   accessor for this), so it may break across openxlsx2 versions without
#'   notice; pass \code{sheet} explicitly to sidestep it entirely.
#' @param cell A cell reference (e.g. \code{"B2"} or \code{"B2:D5"}) to
#'   select and scroll to on open.
#' @param zoom Initial zoom as a scale multiplier, e.g. \code{1.5} for 150%.
#' @param interactive Whether to actually open the viewer. Defaults to
#'   \code{interactive()}; set explicitly to avoid depending on session state.
#' @param browser If \code{TRUE}, force opening in the system browser instead
#'   of the RStudio Viewer pane.
#' @param debug If \code{TRUE}, show the in-viewer debug panel (dump the
#'   viewer instance, list its methods, call any method with an argument).
#' @export
ox_view_xlsx <- function(x, sheet = NULL, cell = NULL, zoom = NULL,
                          interactive = NA, browser = FALSE, debug = FALSE) {
  if (is.null(sheet) && inherits(x, "wbWorkbook")) {
    sheet <- tryCatch({
      priv <- x$.__enclos_env__$private
      priv$get_sheet_index(priv$current_sheet)
    }, error = function(e) NULL)
  }
  .ox_view(x, kind = "xlsx", template = "xlsx_viewer", allow_workbook = TRUE,
           interactive = interactive, browser = browser, debug = debug,
           extra_params = list(sheet = sheet, cell = cell, zoom = zoom))
}

#' Preview a .docx file
#' @inheritParams ox_view_xlsx
#' @param x Path or URL to an existing .docx file.
#' @param page Page to open initially (1-based).
#' @param background Background color behind the page (any valid CSS color).
#' @export
ox_view_docx <- function(x, page = NULL, zoom = NULL, background = NULL,
                          interactive = NA, browser = FALSE, debug = FALSE) {
  .ox_view(x, kind = "docx", template = "docx_viewer",
           interactive = interactive, browser = browser, debug = debug,
           extra_params = list(page = page, zoom = zoom, background = background))
}

#' Preview a .pptx file
#' @inheritParams ox_view_docx
#' @param x Path or URL to an existing .pptx file.
#' @param slide Slide to open initially (1-based).
#' @export
ox_view_pptx <- function(x, slide = NULL, zoom = NULL, background = NULL,
                          interactive = NA, browser = FALSE, debug = FALSE) {
  .ox_view(x, kind = "pptx", template = "pptx_viewer",
           interactive = interactive, browser = browser, debug = debug,
           extra_params = list(slide = slide, zoom = zoom, background = background))
}

#' Preview a .pdf file
#'
#' Uses the bundled 'PDF.js' library. Character maps and image decoders are not
#' bundled, so some CJK text and JPEG 2000 images may not be displayed.
#' Password-protected files are not supported.
#'
#' To copy a table, hold Shift and drag over it. Clicking inside the marked
#' region adds column splits by hand.
#'
#' @inheritParams ox_view_docx
#' @param x Path or URL to an existing .pdf file.
#' @param zoom Initial zoom as a scale multiplier, e.g. \code{1.5} for 150%.
#' @export
ox_view_pdf <- function(x, page = NULL, zoom = NULL, interactive = NA, browser = FALSE) {
  .ox_view(x, kind = "pdf", template = "pdf_viewer",
           interactive = interactive, browser = browser,
           extra_params = list(page = page, zoom = zoom))
}

#' Preview an xlsx, docx, pptx, or pdf file
#'
#' Dispatches to \code{\link{ox_view_xlsx}}, \code{\link{ox_view_docx}},
#' \code{\link{ox_view_pptx}}, or \code{\link{ox_view_pdf}} based on \code{type} if given, otherwise on
#' \code{x}'s file extension (or, for an openxlsx2 \code{wbWorkbook} object,
#' always to the xlsx viewer).
#'
#' In 'webR' no local server can run. The preview is then a single HTML page,
#' which gets the file and the bundled viewer libraries from webR itself, so
#' nothing is downloaded. It only works as long as that webR session is running.
#' The page is shown in the viewer set in \code{getOption("viewer")}. Without a
#' viewer the page is returned and displayed by 'knitr' based tools such as
#' 'quarto-live', for which the call has to be the visible result of the code.
#'
#' @inheritParams ox_view_xlsx
#' @param x Path or URL to an .xlsx/.xlsm/.docx/.pptx/.pdf file, or an
#'   openxlsx2 \code{wbWorkbook} object.
#' @param type Optionally force the format ("xlsx", "docx", "pptx", or "pdf")
#'   instead of guessing it from \code{x}'s extension. Useful when \code{x}
#'   is a URL that doesn't end in the actual file extension (e.g. a download
#'   endpoint with an opaque or query-string path).
#' @param select What to select/open initially - forwarded to the
#'   format-specific parameter that makes sense: sheet name/1-based index
#'   (\code{sheet}) for xlsx, or a 1-based page/slide number
#'   (\code{page}/\code{slide}) for docx/pptx/pdf. For finer control (e.g.
#'   xlsx's separate \code{cell} parameter), call
#'   \code{ox_view_xlsx()}/\code{ox_view_docx()}/\code{ox_view_pptx()}/
#'   \code{ox_view_pdf()} directly instead.
#' @export
ox_view <- function(x, interactive = NA, browser = FALSE, debug = FALSE, type = NULL,
                     zoom = NULL, select = NULL) {
  if (inherits(x, "wbWorkbook")) {
    return(ox_view_xlsx(x, sheet = select, zoom = zoom,
                         interactive = interactive, browser = browser, debug = debug))
  }
  if (!is.character(x) || length(x) != 1) {
    stop("`x` must be a path or URL to a file, or an openxlsx2 wbWorkbook object.", call. = FALSE)
  }
  ext <- if (!is.null(type)) tolower(type) else tolower(tools::file_ext(sub("[?#].*$", "", x)))
  select_int <- if (is.null(select)) NULL else suppressWarnings(as.integer(select))
  switch(ext,
         xlsx = ,
         xlsm = ox_view_xlsx(x, sheet = select, zoom = zoom,
                              interactive = interactive, browser = browser, debug = debug),
         docx = ox_view_docx(x, page = select_int, zoom = zoom,
                              interactive = interactive, browser = browser, debug = debug),
         pptx = ox_view_pptx(x, slide = select_int, zoom = zoom,
                              interactive = interactive, browser = browser, debug = debug),
         pdf = ox_view_pdf(x, page = select_int, zoom = zoom,
                            interactive = interactive, browser = browser),
         stop("Unrecognized file extension '.", ext, "' - expected xlsx, xlsm, docx, pptx, or pdf. ",
              "If `x` doesn't end in its real extension (e.g. a URL with an opaque path), ",
              "pass `type = \"docx\"` (or \"xlsx\"/\"pptx\"/\"pdf\") explicitly.", call. = FALSE)
  )
}
