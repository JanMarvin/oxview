library(testit)

## RStudio Server serves the preview under a proxy prefix (/p/<hash>/session/...),
## so a root-absolute URL such as "/assets/xlsx.mjs" leaves the proxy and 404s,
## which leaves the viewer blank. Every import/fetch in the templates has to be
## relative to the session directory they are copied into.
templates <- list.files(
  system.file("templates", package = "oxview"),
  pattern = "[.](js|html)$", full.names = TRUE
)
code <- unlist(lapply(templates, readLines, warn = FALSE))

assert(
  "templates were found",
  length(templates) > 0
)

assert(
  "templates reference no root-absolute URLs",
  !any(grepl("(from |import *[(]|fetch[(]|src=|href=) *[\"']/", code))
)

## session/<id>/x.js sits two levels below the server root
refs <- unlist(regmatches(code, gregexpr("[.][.]/[.][.]/assets/[A-Za-z0-9._-]+", code)))

assert(
  "every bundled asset the templates import exists",
  length(refs) > 0,
  file.exists(file.path(
    system.file("ooxml-dist", package = "oxview"), basename(refs)
  ))
)

pdfjs_refs <- unlist(regmatches(code, gregexpr("[.][.]/[.][.]/pdfjs/[A-Za-z0-9._-]+[.]mjs", code)))

assert(
  "every bundled PDF.js file the templates use exists",
  length(pdfjs_refs) > 0,
  file.exists(file.path(
    system.file("pdfjs-dist", package = "oxview"), basename(pdfjs_refs)
  ))
)
