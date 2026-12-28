manual <- file.path("files", "R-exts.pdf")
if (!file.exists(manual)) {
  utils::download.file("https://cran.r-project.org/doc/manuals/r-release/R-exts.pdf", manual, mode = "wb")
}
