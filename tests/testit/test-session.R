library(testit)

local_tmp <- tempfile(fileext = ".docx")
writeLines("placeholder content", local_tmp)

built <- oxview:::.ox_build_session(local_tmp, kind = "docx", template = "docx_viewer")

assert(
  ".ox_build_session copies the source file in as workbook.<kind>",
  file.exists(file.path(built$session$dir, "workbook.docx"))
)

assert(
  ".ox_build_session copies the template as index.html and viewer.js",
  file.exists(file.path(built$session$dir, "index.html")),
  file.exists(file.path(built$session$dir, "viewer.js"))
)

assert(
  ".ox_build_session's URL points at the session directory it just built",
  grepl(built$session$id, built$url, fixed = TRUE)
)

assert(
  "debug = TRUE appends the debug query string; debug = FALSE (default) does not",
  grepl("?debug=1", oxview:::.ox_build_session(local_tmp, kind = "docx",
                                                 template = "docx_viewer", debug = TRUE)$url,
        fixed = TRUE),
  !grepl("?debug=1", built$url, fixed = TRUE)
)

set.seed(1)
first <- oxview:::.ox_new_session_dir()$id
draw <- runif(1)
set.seed(1)
assert(
  "the session id neither depends on nor changes the random seed",
  !identical(sub(".*_", "", oxview:::.ox_new_session_dir()$id), sub(".*_", "", first)),
  identical(runif(1), draw)
)

## extra_params (used by ox_view_docx(x, page=, zoom=, background=) etc.)
built_extra <- oxview:::.ox_build_session(
  local_tmp, kind = "docx", template = "docx_viewer",
  extra_params = list(page = 3, zoom = 1.5, background = NULL)
)
assert(
  "extra_params are appended to the URL as a query string, NULLs dropped",
  grepl("page=3", built_extra$url, fixed = TRUE),
  grepl("zoom=1.5", built_extra$url, fixed = TRUE),
  !grepl("background", built_extra$url, fixed = TRUE)
)

unlink(local_tmp)
oxview::ox_stop_server()

shown <- character()
old_options <- options(viewer = function(url, ...) shown <<- url)
old_mode <- Sys.getenv("RSTUDIO_PROGRAM_MODE", unset = NA)
local_pdf <- tempfile(fileext = ".pdf")
writeLines("placeholder content", local_pdf)

Sys.setenv(RSTUDIO_PROGRAM_MODE = "desktop")
oxview::ox_view_pdf(local_pdf, page = 2, zoom = 1.5, interactive = TRUE)
assert(
  "RStudio Desktop gets a file, with the options and the libraries next to it",
  basename(shown) == "index.html",
  grepl("?page=2&zoom=1.5", readLines(file.path(dirname(shown), "config.js")), fixed = TRUE),
  any(grepl("./config.js", readLines(shown), fixed = TRUE)),
  any(grepl("Content-Security-Policy", readLines(shown), fixed = TRUE)),
  file.exists(file.path(dirname(shown), "..", "..", "pdfjs", "pdf.min.mjs"))
)

Sys.setenv(RSTUDIO_PROGRAM_MODE = "server")
oxview::ox_view_pdf(local_pdf, interactive = TRUE)
assert("other viewers get the address", startsWith(shown, "http://127.0.0.1:"))

options(old_options)
if (is.na(old_mode)) Sys.unsetenv("RSTUDIO_PROGRAM_MODE") else Sys.setenv(RSTUDIO_PROGRAM_MODE = old_mode)
unlink(local_pdf)
