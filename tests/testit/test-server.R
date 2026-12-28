library(testit)

oxview::ox_stop_server()
port <- oxview::ox_start_server()
handlers <- get(".httpd.handlers.env", envir = asNamespace("tools"))

assert(
  "ox_start_server returns the port of the R help server",
  port > 0L,
  identical(oxview::ox_start_server(), port),
  is.function(handlers[["oxview"]])
)

assert(
  "unrecognized paths return 404",
  oxview:::.ox_handler("/custom/oxview/nonsense/path")[["status code"]] == 404L
)

assert(
  "paths can not escape their directory",
  oxview:::.ox_handler("/custom/oxview/assets/../DESCRIPTION")[["status code"]] == 403L
)

resp <- oxview:::.ox_handler("/custom/oxview/assets/xlsx.mjs")
assert(
  "bundled JavaScript is served with a JavaScript content type",
  resp[["status code"]] == 200L,
  resp[["content-type"]] == "application/javascript"
)

assert(
  "response elements are in the order the help server expects",
  identical(names(resp), c("payload", "content-type", "headers", "status code"))
)

assert(
  "responses carry a restrictive Content-Security-Policy header",
  any(grepl("^Content-Security-Policy: default-src 'self'", resp$headers))
)

old_mode <- Sys.getenv("RSTUDIO_PROGRAM_MODE", unset = NA)
Sys.unsetenv("RSTUDIO_PROGRAM_MODE")
asset <- "/custom/oxview/assets/index.mjs"
status <- function(host) {
  headers <- charToRaw(paste0("Request-Method: GET\nHost: ", host, "\n"))
  oxview:::.ox_handler(asset, NULL, NULL, headers)[["status code"]]
}
assert(
  "only requests for this machine are answered",
  status("127.0.0.1:1234") != 403L,
  status("localhost:9000") != 403L,
  status("evil.test:1234") == 403L,
  status("127.0.0.1.evil.test") == 403L
)
Sys.setenv(RSTUDIO_PROGRAM_MODE = "server")
assert("RStudio Server's proxy is let through", status("rstudio.example.org") != 403L)
if (is.na(old_mode)) Sys.unsetenv("RSTUDIO_PROGRAM_MODE") else Sys.setenv(RSTUDIO_PROGRAM_MODE = old_mode)

oxview::ox_stop_server()
assert(
  "ox_stop_server removes the handler",
  !exists("oxview", envir = handlers, inherits = FALSE)
)
