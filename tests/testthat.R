# This file is part of the standard setup for testthat.
# It is recommended that you do not modify it.
#
# Where should you do additional test configuration?
# Learn more about the roles of various files in:
# * https://r-pkgs.org/testing-design.html#sec-tests-files-overview
# * https://testthat.r-lib.org/articles/special-files.html

library(testthat)
library(doorbell)

# If R crashes on GitHub, the last test in the output is the one that ran.
if (Sys.getenv("CI") == "true") {
  reporter <- MultiReporter$new(
    list(LocationReporter$new(), CheckReporter$new())
  )
  test_check("doorbell", reporter = reporter)
} else {
  test_check("doorbell")
}
