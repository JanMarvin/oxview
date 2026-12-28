# Preview a .pdf file

Uses the bundled 'PDF.js' library. Character maps and image decoders are
not bundled, so some CJK text and JPEG 2000 images may not be displayed.
Password-protected files are not supported.

## Usage

``` r
ox_view_pdf(x, page = NULL, zoom = NULL, interactive = NA, browser = FALSE)
```

## Arguments

- x:

  Path or URL to an existing .pdf file.

- page:

  Page to open initially (1-based).

- zoom:

  Initial zoom as a scale multiplier, e.g. `1.5` for 150%.

- interactive:

  Whether to actually open the viewer. Defaults to
  [`interactive()`](https://rdrr.io/r/base/interactive.html); set
  explicitly to avoid depending on session state.

- browser:

  If `TRUE`, force opening in the system browser instead of the RStudio
  Viewer pane.

## Details

To copy a table, hold Shift and drag over it. Clicking inside the marked
region adds column splits by hand.
