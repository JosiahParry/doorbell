<!-- This page is about the source, so it names files. -->
<!-- vale Ricochet.Internals = NO -->

# Work on doorbell

doorbell is an R package with a web server in Rust.
R code is in `R/`, Rust code in `src/rust/src/`, and tests in `tests/testthat/`.
To write an app with doorbell, read `inst/skills/doorbell/SKILL.md` instead.

## Commands

You need R 4.4 or later, Rust 1.85 or later, [air](https://posit-dev.github.io/air/), and [`just`](https://just.systems).

| Command | What it does |
| --- | --- |
| `just` | Lists the recipes |
| `just fmt` | Formats the Rust and R code |
| `just hooks` | Checks prose and messages on each commit from now on |
| `just syntax` | Checks the prose now |
| `Rscript -e 'devtools::test()'` | Compiles, and runs every test |
| `Rscript -e 'devtools::test(filter = "^router$")'` | Runs `test-router.R` |
| `Rscript -e 'devtools::document()'` | Writes `man/` and `NAMESPACE` |

If you change only R code, skip the compiler:

```sh
Rscript -e 'pkgload::load_all(compile = FALSE)' -e 'source("inst/examples/api.R")'
```

`library(doorbell)` loads the installed package, not your changes.

## Code

- Write in Rust what you can do without R: routes, files, caches, and streams.
- `R/handler.R` runs for every request, so measure with `bench/run.sh` before and after you change it.
- Write JSON with yyjsonr, never `jsonlite`.
- For a new function, write documentation and a test, and add it to `_pkgdown.yml`.
- Don't edit `NEWS.md`, `man/`, `NAMESPACE`, or `R/extendr-wrappers.R`, which are generated.
- In Rust, import each crate once with a nested `use`, and don't write `pub use`.

## Tests

- In a test, `local_app()` starts a router on a free port, and `ask()` sends it a request.
- Never block R in a test, because the handler runs in the same process.
- Write tests that run without the internet, and skip them if a suggested package is missing.
- Write a test for each file in `inst/examples/`, and put the command to run it in the first comment.

## Commits

- Write [conventional commits](https://www.conventionalcommits.org), such as `fix: answer HEAD requests`.
- The changelog comes from them, so say what changed for a user.
- `feat` is for a new function or argument, `enh` for an improvement, and `docs`, `test`, or `refactor` for the rest.
