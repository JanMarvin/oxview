library(testit)

local_tmp <- tempfile(fileext = ".xlsx")
writeLines("placeholder content", local_tmp)

## stands in for webR: numbers the URLs and keeps what the modules contain
seen <- new.env()
seen$code <- character()
seen$n <- 0L
to_url <- function(path, type) {
  seen$n <- seen$n + 1L
  if (type == "text/javascript") {
    seen$code <- c(seen$code, readChar(path, file.size(path), useBytes = TRUE))
  }
  paste0("blob:test/", seen$n)
}

for (kind in c("xlsx", "docx", "pptx", "pdf")) {
  page <- oxview:::.ox_standalone(local_tmp, kind = kind, template = paste0(kind, "_viewer"), to_url = to_url)
  assert(
    "the standalone page only refers to blob URLs",
    grepl("file: \"blob:test/", page$html, fixed = TRUE),
    grepl("type=\"importmap\"", page$html, fixed = TRUE),
    !grepl("./viewer.js", page$html, fixed = TRUE),
    grepl("default-src 'none';", page$html, fixed = TRUE),
    grepl("frame-src 'none';", page$html, fixed = TRUE),
    !grepl("script-src[^;]*unsafe-inline", page$html),
    !grepl("https://cdn", page$html, fixed = TRUE)
  )
}

assert(
  "no module imports a relative path",
  !any(grepl("(from|import|import[(]) ?[\"'`][.]{1,2}/", seen$code, useBytes = TRUE))
)

## stands in for webr::eval_js()
quoted <- encodeString("a'+alert(1)+'\\.xlsx", quote = "'")
assert(
  "a file name cannot leave the JavaScript string",
  identical(quoted, "'a\\'+alert(1)+\\'\\\\.xlsx'")
)

rm(list = "libs", envir = oxview:::.ox_env)
unlink(local_tmp)
