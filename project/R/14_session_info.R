# 14_session_info.R
#
# Records the version of R and of every package the scripts use, so a rerun can
# be compared with the setup that produced the results. Run it after the other
# scripts; it reads no data.
#
# Output
#   output/session_info.txt   R version, platform, the version of each package
#                             the scripts in R/ and ../hand-coding/R/ load, and
#                             sessionInfo() with those packages attached
#
# Run from the project/ folder:
#   Rscript R/14_session_info.R

# Packages loaded by the scripts. The last four are used only by hand-coding/R/.
pkgs <- c("dplyr", "readr", "readxl", "stringr", "tidyr", "purrr", "httr2",
          "jsonlite", "openxlsx", "tm", "topicmodels", "slam")

# Version of each package, or a note when it is not installed
versions <- vapply(pkgs, function(p) {
  if (requireNamespace(p, quietly = TRUE)) as.character(packageVersion(p)) else "not installed"
}, character(1))

# Attach the installed ones so sessionInfo() lists them with their versions
for (p in pkgs[versions != "not installed"]) {
  suppressPackageStartupMessages(library(p, character.only = TRUE))
}

out <- c(
  paste("Written by R/14_session_info.R on", format(Sys.Date(), "%d %b %Y")),
  "",
  R.version.string,
  paste("Platform:", R.version$platform),
  "",
  "Packages used by the scripts:",
  sprintf("  %-12s %s", pkgs, versions),
  "",
  "sessionInfo():",
  capture.output(sessionInfo())
)

dir.create("output", showWarnings = FALSE)
writeLines(out, "output/session_info.txt")
message("Wrote output/session_info.txt")
