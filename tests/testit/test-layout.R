## Renders the viewer pages at several widths in a headless browser and reports
## controls which leave the window or their button. Set OXVIEW_CHROME if the
## browser is not found.
chrome <- c(
  Sys.getenv("OXVIEW_CHROME"),
  Sys.which(c("google-chrome", "chromium", "chromium-browser")),
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
)
chrome <- chrome[nzchar(chrome) & file.exists(chrome)]

if (length(chrome)) {
  pages <- character()
  for (kind in c("docx", "pptx", "pdf", "xlsx")) {
    page <- readLines(file.path(oxview:::.ox_template_root(), paste0(kind, "_viewer.html")))
    page <- page[!grepl("./viewer.js", page, fixed = TRUE)]
    page <- paste(page, collapse = "\n")
    page <- gsub("&", "&amp;", page, fixed = TRUE)
    page <- gsub("\"", "&quot;", page, fixed = TRUE)
    for (width in c(320, 360, 480, 600, 1000)) {
      pages <- c(pages, sprintf(
        "<iframe title=\"%s %d\" style=\"width:%dpx;height:500px;border:0\" srcdoc=\"%s\"></iframe>",
        kind, width, width, page
      ))
    }
  }

  check <- "
  window.addEventListener('load', () => {
    const texts = {
      'page-indicator': 'Page 1000 / 1000', 'page-count': '/ 1000', 'zoom-indicator': '400%',
      'load-status': 'Ready (background loading may continue)', 'word-count': 'Words: 100,000',
      'selection-count': 'Selected: 10,000 words', 'status': 'Searching', 'find-status': '100 of 1000'
    };
    const found = [];
    for (const frame of document.querySelectorAll('iframe')) {
      const doc = frame.contentDocument;
      const win = frame.contentWindow;
      for (const [id, text] of Object.entries(texts)) {
        const el = doc.getElementById(id);
        if (el) el.textContent = text;
      }
      const search = doc.getElementById('searchbar');
      if (search) search.style.display = 'flex';
      const outline = doc.getElementById('btn-outline');
      if (outline) outline.style.display = '';
      for (const el of doc.querySelectorAll('button, input, label, span, textarea')) {
        const box = el.getBoundingClientRect();
        if (!box.width || el.id === 'clip-helper') continue;
        let bad = box.left < -1 || box.right > win.innerWidth + 1;
        if (el.tagName === 'BUTTON') {
          bad = bad || el.scrollWidth > el.clientWidth + 1 || el.scrollHeight > el.clientHeight + 1;
        }
        if (bad) found.push(frame.title + ': ' + (el.id || el.textContent.trim()));
      }
    }
    document.getElementById('result').textContent = 'checked;' + found.join(';');
  });
  "

  harness <- tempfile(fileext = ".html")
  writeLines(c(
    "<!DOCTYPE html><html><body><pre id=\"result\"></pre>",
    "<script>", check, "</script>", pages, "</body></html>"
  ), harness)

  profile <- tempfile("chrome-")
  dom <- system2(chrome[1], c(
    "--headless", "--disable-gpu", "--no-sandbox", "--dump-dom",
    paste0("--user-data-dir=", shQuote(profile)),
    shQuote(paste0("file://", normalizePath(harness, winslash = "/")))
  ), stdout = TRUE, stderr = FALSE, timeout = 60)
  unlink(c(harness, profile), recursive = TRUE)

  result <- grep("<pre id=\"result\">checked;", dom, fixed = TRUE, value = TRUE)

  assert("the browser ran the layout check", length(result) == 1)

  assert("no control overflows at any width", {
    overflow <- sub("</pre>.*", "", sub(".*<pre id=\"result\">checked;", "", result))
    if (nzchar(overflow)) message(gsub(";", "\n", overflow, fixed = TRUE))
    (!nzchar(overflow))
  })
}
