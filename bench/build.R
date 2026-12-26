# Compile the committed source with optimizations, outside the checkout, and
# print its path. pkgload compiles without them by default, which makes
# doorbell several times slower.
root <- system2("git", c("rev-parse", "--show-toplevel"), stdout = TRUE)
cache <- path.expand(tools::R_user_dir("doorbell-bench", "cache"))
source_dir <- file.path(cache, "source")
target <- file.path(cache, "target")

run <- function(command, args, ...) {
  if (system2(command, args, ...) != 0) {
    stop(command, " failed")
  }
}

unlink(source_dir, recursive = TRUE)
dir.create(source_dir, recursive = TRUE)
tarball <- tempfile(fileext = ".tar")
run("git", c("-C", root, "archive", "-o", tarball, "HEAD"))
# cargo compares times, so `-m` gives every file the current one.
run("tar", c("-xmf", tarball, "-C", source_dir))
run(
  "cargo",
  c(
    "build --quiet --release --lib",
    "--manifest-path",
    file.path(source_dir, "src/rust/Cargo.toml"),
    "--target-dir",
    target
  )
)
setwd(file.path(source_dir, "src"))
Sys.setenv(PKG_LIBS = paste0("-L", target, "/release -ldoorbell"))
r <- file.path(R.home("bin"), "R")
run(
  r,
  c("CMD", "SHLIB", "-o", "doorbell.so", "entrypoint.c"),
  stdout = FALSE,
  stderr = FALSE
)
cat(source_dir, "\n", sep = "")
