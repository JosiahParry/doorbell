default:
    just --list

# Format the Rust and R code.
fmt:
    cargo fmt --manifest-path src/rust/Cargo.toml
    air format .

# Check commit messages and prose on every commit. Needs prek, git-sv and vale.
hooks:
    vale sync
    prek install

# Lint prose in DESCRIPTION and .md and .R files with Vale.
syntax:
    prek run --all-files

# Build the website in _site. dev/site/build.R says what it needs.
site:
    Rscript dev/site/build.R

# Build the website and serve it with doorbell.
site-serve: site
    Rscript -e 'pkgload::load_all(compile = FALSE)' -e 'runStaticServer("_site", port = 8080)'

# Write NEWS.md from the commits. The release workflow does this for each tag.
news:
    git sv changelog --all --add-next -o NEWS.md
