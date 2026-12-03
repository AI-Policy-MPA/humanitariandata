# hdx_helpers.R
#
# Functions shared by R/03_download_shcc.R and R/07_download_shcc_versions.R
# (sourced by them; not run on its own).
#
# HDX sits behind a web firewall that sometimes answers automated requests with
# a challenge (HTTP 202 and an "x-amzn-waf-action" header) instead of the data,
# for example after many requests in a short time. These functions wait and try
# again, check that a download really is an Excel file, and stop with a clear
# message if HDX keeps refusing.

library(httr2)

hdx_ua <- "MPA 2479 class project (Brown University)"

hdx_challenged <- function(resp) {
  resp_status(resp) == 202 || resp_header_exists(resp, "x-amzn-waf-action")
}

hdx_request <- function(url) {
  request(url) |>
    req_user_agent(hdx_ua) |>
    req_retry(max_tries = 6, backoff = \(i) 20 * i,
              is_transient = \(r) hdx_challenged(r) || resp_status(r) %in% c(429, 500, 502, 503))
}

hdx_refused <- function() {
  stop("HDX answered with a firewall challenge instead of the data. HDX limits repeated ",
       "automated requests: wait 15 minutes or so and run the script again.", call. = FALSE)
}

# The metadata of one HDX resource (file): name, download url, dates
hdx_resource <- function(id) {
  resp <- hdx_request("https://data.humdata.org/api/3/action/resource_show") |>
    req_url_query(id = id) |>
    req_perform()
  if (hdx_challenged(resp)) hdx_refused()
  resp_body_json(resp)$result
}

# Download a file; an .xlsx file is a zip archive, so it must start with "PK"
hdx_download <- function(url, path) {
  part <- paste0(path, ".part")
  resp <- hdx_request(url) |> req_perform(path = part)
  if (hdx_challenged(resp)) {
    unlink(part)
    hdx_refused()
  }
  if (!identical(readBin(part, "raw", 2), charToRaw("PK"))) {
    unlink(part)
    stop("The download from ", url, " is not an Excel file.", call. = FALSE)
  }
  file.rename(part, path)
  invisible(path)
}
