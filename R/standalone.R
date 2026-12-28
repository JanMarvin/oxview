## Where no local server can run (webR), the preview is a single HTML page. webR
## keeps the installed package in its own file system, so every file the page
## needs is handed to the browser as a blob URL. An import map connects the
## module names with these URLs.
.ox_blob_url <- function(path, type) {
  eval_js <- getExportedValue("webr", "eval_js")
  eval_js(sprintf("URL.createObjectURL(new Blob([Module.FS.readFile(%s)], {type: '%s'}))",
                  encodeString(normalizePath(path), quote = "'"), type))
}

.ox_standalone <- function(src_path, kind, template, query = "", to_url = .ox_blob_url) {
  tmp <- tempfile()
  on.exit(unlink(tmp))

  ## the bundled libraries do not change, their URLs are created once per session
  if (is.null(.ox_env$libs)) {
    root <- .ox_asset_root()
    pdfjs <- .ox_pdfjs_root()

    wasm <- paste0(c("docx", "pptx", "xlsx"), "_parser_bg.wasm")
    assets <- c(wasm, "mathjax-stix2.js")
    types <- c(rep("application/wasm", length(wasm)), "text/javascript")
    asset_urls <- character()
    for (i in seq_along(assets)) {
      asset_urls[[assets[i]]] <- to_url(file.path(root, assets[i]), types[i])
    }

    imports <- character()
    modules <- list.files(root)
    modules <- modules[tools::file_ext(modules) %in% c("js", "mjs") & modules != "mathjax-stix2.js"]
    for (module in modules) {
      path <- file.path(root, module)
      code <- readChar(path, file.size(path), useBytes = TRUE)
      ## a blob URL has no directory to resolve relative addresses against
      for (statement in c("from", "import", "import(")) {
        for (quote in c("\"", "'", "`")) {
          code <- gsub(paste0(statement, quote, "./"), paste0(statement, quote, "ox/"), code,
                       fixed = TRUE, useBytes = TRUE)
        }
      }
      for (asset in assets) {
        code <- gsub(paste0("new URL(\"", asset, "\",import.meta.url)"),
                     paste0("new URL(\"", asset_urls[[asset]], "\")"), code,
                     fixed = TRUE, useBytes = TRUE)
      }
      writeBin(charToRaw(code), tmp)
      imports[[paste0("ox/", module)]] <- to_url(tmp, "text/javascript")
    }
    imports[["ox/pdf.min.mjs"]] <- to_url(file.path(pdfjs, "pdf.min.mjs"), "text/javascript")

    fonts <- list.files(file.path(pdfjs, "standard_fonts"))
    fonts <- fonts[tools::file_ext(fonts) %in% c("pfb", "ttf")]
    font_urls <- character()
    for (font in fonts) {
      font_urls[[font]] <- to_url(file.path(pdfjs, "standard_fonts", font), "application/octet-stream")
    }

    .ox_env$libs <- list(
      imports = imports,
      worker = to_url(file.path(pdfjs, "pdf.worker.min.mjs"), "text/javascript"),
      fonts = font_urls
    )
  }

  imports <- .ox_env$libs$imports
  for (script in c("ox_tables.js", "ox_media.js", "ox_find.js", "ox_outline.js", paste0(template, ".js"))) {
    code <- readLines(file.path(.ox_template_root(), script), warn = FALSE, encoding = "UTF-8")
    code <- paste(code, collapse = "\n")
    code <- gsub("\"../../assets/", "\"ox/", code, fixed = TRUE)
    code <- gsub("\"../../pdfjs/pdf.min.mjs\"", "\"ox/pdf.min.mjs\"", code, fixed = TRUE)
    code <- gsub("from \"./", "from \"ox/", code, fixed = TRUE)
    if (grepl("from \"../", code, fixed = TRUE)) {
      stop("Unresolved import in ", script, call. = FALSE)
    }
    writeLines(code, tmp, useBytes = TRUE)
    imports[[paste0("ox/", script)]] <- to_url(tmp, "text/javascript")
  }

  fonts <- .ox_env$libs$fonts
  config <- paste0(
    "window.oxConfig = {\n",
    "query: \"", query, "\",\n",
    "file: \"", to_url(src_path, .ox_mime_for_ext(kind)), "\",\n",
    "worker: \"", .ox_env$libs$worker, "\",\n",
    "fonts: {", paste0("\"", names(fonts), "\": \"", fonts, "\"", collapse = ", "), "}\n",
    "};"
  )
  import_map <- paste0("{\"imports\": {\n",
                       paste0("\"", names(imports), "\": \"", imports, "\"", collapse = ",\n"),
                       "\n}}")

  html <- readLines(file.path(.ox_template_root(), paste0(template, ".html")),
                    warn = FALSE, encoding = "UTF-8")
  html <- paste(html, collapse = "\n")
  ## only blob and data URLs are listed, the browser blocks any network request.
  ## Inline scripts need the nonce. tempfile() leaves the user's random seed alone
  nonce <- paste0(basename(tempfile("")), basename(tempfile("")))
  csp <- paste(
    "default-src 'none';",
    paste0("script-src blob: 'nonce-", nonce, "' 'wasm-unsafe-eval';"),
    "style-src 'unsafe-inline';",
    "img-src data: blob:;",
    "font-src data: blob:;",
    "connect-src data: blob:;",
    "worker-src data: blob:;",
    "frame-src 'none';",
    "object-src 'none';",
    "base-uri 'none';",
    "form-action 'none'"
  )
  html <- sub("<head>", paste0("<head>\n<meta http-equiv=\"Content-Security-Policy\" content=\"", csp, "\">"),
              html, fixed = TRUE)
  html <- sub(
    "<script type=\"module\" src=\"./viewer.js\"></script>",
    paste0("<script nonce=\"", nonce, "\">\n", config, "\n</script>\n",
           "<script nonce=\"", nonce, "\" type=\"importmap\">\n", import_map, "\n</script>\n",
           "<script nonce=\"", nonce, "\" type=\"module\">import \"ox/", template, ".js\";</script>"),
    html, fixed = TRUE
  )

  compat <- paste(readLines(file.path(.ox_template_root(), "ox_compat.js"), warn = FALSE), collapse = "\n")
  html <- sub(
    "<script src=\"./ox_compat.js\"></script>",
    paste0("<script nonce=\"", nonce, "\">\n", compat, "\n</script>"),
    html, fixed = TRUE
  )

  structure(list(html = html), class = "oxview_page")
}

.ox_iframe <- function(html) {
  html <- gsub("&", "&amp;", html, fixed = TRUE)
  html <- gsub("\"", "&quot;", html, fixed = TRUE)
  paste0("<iframe allow=\"clipboard-write\" style=\"width:100%;height:600px;border:1px solid #ccc;\" ",
         "srcdoc=\"", html, "\"></iframe>")
}

#' @exportS3Method knitr::knit_print
knit_print.oxview_page <- function(x, ...) {
  ## the same as knitr::asis_output(), without adding a dependency
  structure(.ox_iframe(x$html), class = "knit_asis", knit_cacheable = NA)
}

#' @export
print.oxview_page <- function(x, ...) {
  cat("oxview preview page: no viewer available to show it\n")
  invisible(x)
}
