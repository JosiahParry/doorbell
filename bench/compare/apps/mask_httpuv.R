# The httpuv app, without changes to it.
pkgload::load_all(Sys.getenv("DOORBELL_SOURCE"), compile = FALSE, quiet = TRUE)
mask_httpuv("httpuv")
source("httpuv.R")
