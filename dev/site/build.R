#!/usr/bin/env Rscript

# Build the website: Rscript dev/site/build.R [outdir]
#
# The home page is README.md, the guides are vignettes/articles, the reference
# is man/, and the examples are inst/examples. _pkgdown.yml sets the order.
# basecoat draws the pages, pandoc converts Markdown, and downlit highlights R
# code and links it to the reference. Every page has a Markdown copy next to it.
#
# Needs pandoc and the packages in the library() and `::` calls below.

library(basecoat)
library(htmltools)

args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args) > 0) args[[1]] else "_site"
config <- yaml::read_yaml("_pkgdown.yml")
version <- read.dcf("DESCRIPTION", "Version")[[1]]
repo <- "https://github.com/JosiahParry/doorbell"
search_index <- list()

read_text <- function(path) {
  paste(readLines(path, warn = FALSE), collapse = "\n")
}

write_text <- function(x, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(enc2utf8(x), path, useBytes = TRUE)
}

pandoc <- function(text, from, to) {
  args <- c("--from", from, "--to", to, "--wrap", "preserve")
  html <- system2("pandoc", args, input = enc2utf8(text), stdout = TRUE)
  paste(html, collapse = "\n")
}

to_html <- function(md) pandoc(md, "gfm+fenced_divs", "html")

# Run the R chunks of an article, and put their output under them.
run_article <- function(md) {
  if (!"package:doorbell" %in% search()) {
    if (requireNamespace("doorbell", quietly = TRUE)) {
      library(doorbell)
    } else {
      pkgload::load_all(quiet = TRUE)
    }
  }
  # Promises print after their chunk ends, so a hidden chunk waits for them.
  wait <- c(
    "",
    "```{r, echo=FALSE}",
    "for (i in 1:50) if (!later::loop_empty()) later::run_now(0.1)",
    "```"
  )
  lines <- strsplit(md, "\n")[[1]]
  fences <- grep("^```", lines)
  ends <- fences[c(FALSE, TRUE)]
  ends <- ends[startsWith(lines[fences[c(TRUE, FALSE)]], "```{r")]
  lines[ends] <- paste(c("```", wait), collapse = "\n")
  litedown::reactor(comment = "#> ", print = NA)
  md <- litedown::fuse(
    text = lines,
    output = "markdown",
    envir = new.env(parent = globalenv()),
    quiet = TRUE
  )
  # pandoc reads "```r", not "``` {.r}".
  md <- paste(md, collapse = "\n")
  gsub("(^|\n)``` \\{\\.([a-z]+)[^}\n]*\\}", "\\1```\\2", md)
}

# Pages ------------------------------------------------------------------------

# A group is a list of `title`, `desc` and `items`. An item is a list of `href`,
# `title` and `desc`. The sidebar and the index pages both come from groups.
index_body <- function(title, groups) {
  tagList(
    tags$h1(title),
    lapply(groups, function(group) {
      tagList(
        tags$h2(id = make_id(group$title), group$title),
        if (!is.null(group$desc)) tags$p(group$desc),
        tags$ul(
          class = "index-list",
          lapply(group$items, function(item) {
            tags$li(tags$a(href = item$href, item$title), tags$p(item$desc))
          })
        )
      )
    })
  )
}

index_md <- function(title, groups, prefix = "") {
  lines <- lapply(groups, function(group) {
    items <- vapply(
      group$items,
      \(x) {
        sprintf("- [%s](%s%s): %s", x$title, prefix, md_name(x$href), x$desc)
      },
      ""
    )
    c("", paste("##", group$title), "", items)
  })
  c(paste("#", title), unlist(lines))
}

md_name <- function(path) sub("\\.html$", ".md", path)

make_id <- function(x) gsub("^-|-$", "", gsub("[^a-z0-9]+", "-", tolower(x)))

# Write `body`, an HTML string or tags, as a page of the site.
write_page <- function(path, title, body, md, section = "", groups = list()) {
  up <- strrep("../", lengths(regmatches(path, gregexpr("/", path))))
  root <- if (nzchar(up)) up else ""
  options(
    downlit.topic_path = paste0(root, "reference/"),
    downlit.article_path = paste0(root, "articles/")
  )
  main <- xml2::read_html(as.character(tags$main(class = "site-main", body)))
  main <- xml2::xml_find_first(main, "//main")

  # A Quarto callout. Its heading is a title, not a section of the page.
  for (callout in xml2::xml_find_all(
    main,
    ".//*[starts-with(@class, 'callout-')]"
  )) {
    type <- sub("^callout-([a-z]+).*", "\\1", xml2::xml_attr(callout, "class"))
    xml2::xml_set_name(callout, "div")
    xml2::xml_set_attr(callout, "class", paste0("callout callout-", type))
    heading <- xml2::xml_find_first(callout, "./h1 | ./h2 | ./h3 | ./h4")
    if (inherits(heading, "xml_missing")) {
      label <- paste0(toupper(substr(type, 1, 1)), substring(type, 2))
      heading <- xml2::xml_add_child(callout, "p", label, .where = 0)
    }
    xml2::xml_set_name(heading, "p")
    xml2::xml_set_attr(heading, "class", "callout-title")
  }

  # Code written by pandoc is in a <div> with a link on every line.
  xml2::xml_remove(xml2::xml_find_all(main, ".//pre//a[@aria-hidden]"))
  for (table in xml2::xml_find_all(main, ".//table")) {
    xml2::xml_set_attr(table, "class", "table")
    xml2::xml_add_parent(table, "div", class = "table-scroll")
  }
  downlit::downlit_html_node(main)
  # basecoat is not on CRAN, so rdrr.io has no pages for it.
  for (a in xml2::xml_find_all(
    main,
    ".//a[contains(@href, '/pkg/basecoat/man/')]"
  )) {
    topic <- basename(xml2::xml_attr(a, "href"))
    url <- paste0("https://ricochet-rs.github.io/basecoat/reference/", topic)
    xml2::xml_set_attr(a, "href", url)
  }

  # One entry in the search index for each section.
  headings <- xml2::xml_find_all(main, ".//h1 | .//h2 | .//h3")
  toc <- list()
  for (heading in headings) {
    name <- xml2::xml_text(heading, trim = TRUE)
    id <- xml2::xml_attr(heading, "id")
    if (xml2::xml_name(heading) != "h1" && is.na(id)) {
      id <- make_id(name)
      xml2::xml_set_attr(heading, "id", id)
    }
    anchor <- if (is.na(id)) "" else paste0("#", id)
    after <- xml2::xml_find_all(
      heading,
      "following-sibling::*[not(self::h1 or self::h2 or self::h3)]"
    )
    n <- xml2::xml_find_num(
      heading,
      "count(following-sibling::*[self::h1 or self::h2 or self::h3][1]/preceding-sibling::*) - count(preceding-sibling::*) - 1"
    )
    if (n >= 0) {
      after <- utils::head(after, n)
    }
    text <- paste(xml2::xml_text(after), collapse = " ")
    search_index[[length(search_index) + 1]] <<- list(
      page = title,
      heading = if (nzchar(anchor)) name else "",
      url = paste0(path, anchor),
      text = substr(gsub("\\s+", " ", text), 1, 1200)
    )
    if (xml2::xml_name(heading) == "h2") {
      toc <- c(toc, list(tags$li(tags$a(href = anchor, name))))
    }
  }

  link <- function(label, href) {
    bc_nav_item(label, href = paste0(root, href), current = label == section)
  }
  page <- tagList(
    tags$header(
      class = "site-header",
      tags$div(
        class = "site-container",
        tags$a(
          class = "site-brand",
          href = paste0(root, "index.html"),
          HTML(read_text("branding/doorbell-mark.svg")),
          "doorbell"
        ),
        bc_badge(version, variant = "secondary"),
        tags$nav(
          class = "site-nav",
          link("Guides", "articles/index.html"),
          link("Reference", "reference/index.html"),
          link("Examples", "examples/index.html"),
          link("News", "news.html")
        ),
        bc_button(
          "Search",
          bc_kbd("/"),
          id = "search-button",
          variant = "outline",
          size = "sm"
        ),
        bc_nav_item("GitHub", href = repo),
        bc_theme_switcher()
      )
    ),
    tags$div(
      class = "site-container site-shell",
      `data-sidebar` = if (length(groups) > 0) NA,
      if (length(groups) > 0) {
        tags$nav(
          class = "site-sidebar",
          lapply(groups, function(group) {
            tagList(
              tags$p(class = "rail-title", group$title),
              tags$ul(lapply(group$items, function(item) {
                here <- if (basename(path) == item$href) "page"
                tags$li(tags$a(
                  href = item$href,
                  `aria-current` = here,
                  item$title
                ))
              }))
            )
          })
        )
      },
      HTML(as.character(main)),
      if (length(toc) > 1) {
        tags$nav(
          class = "site-toc",
          `aria-label` = "On this page",
          tags$p(class = "rail-title", "On this page"),
          tags$ul(toc)
        )
      }
    ),
    tags$dialog(
      id = "search",
      `aria-label` = "Search",
      tags$input(
        type = "search",
        class = "input",
        placeholder = "Search the documentation",
        `aria-label` = "Search the documentation"
      ),
      tags$ul()
    )
  )
  full_title <- if (title == "doorbell") title else paste(title, "| doorbell")
  html <- c(
    "<!doctype html>",
    '<html lang="en">',
    "<head>",
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    as.character(tags$title(full_title)),
    sprintf(
      '<link rel="alternate" type="text/markdown" href="%s">',
      basename(md_name(path))
    ),
    sprintf('<link rel="icon" href="%sfavicon.svg">', root),
    sprintf(
      '<link rel="stylesheet" href="%s%s">',
      root,
      c("basecoat.css", "theme.css", "site.css")
    ),
    sprintf('<script src="%ssite.js" data-root="%s"></script>', root, root),
    sprintf('<script src="%sbasecoat.js" defer></script>', root),
    "</head>",
    "<body>",
    as.character(page),
    "</body>",
    "</html>"
  )
  write_text(html, file.path(out, path))
  write_text(md, file.path(out, md_name(path)))
}

# Files ------------------------------------------------------------------------

unlink(out, recursive = TRUE)
dir.create(out)
from_basecoat <- \(...) system.file("basecoat", ..., package = "basecoat")
copied <- file.copy(
  c(
    from_basecoat("basecoat-lyra.min.css"),
    from_basecoat("js", "basecoat.min.js"),
    "dev/site/theme.css",
    "dev/site/site.css",
    "dev/site/site.js",
    "pkgdown/favicon/favicon.svg"
  ),
  file.path(
    out,
    c(
      "basecoat.css",
      "basecoat.js",
      "theme.css",
      "site.css",
      "site.js",
      "favicon.svg"
    )
  )
)
stopifnot(copied)

# Reference --------------------------------------------------------------------

files <- list.files("man", "\\.Rd$", full.names = TRUE)
names <- sub("\\.Rd$", "", basename(files))
aliases <- lapply(files, function(file) {
  lines <- grep("^\\\\alias\\{", readLines(file), value = TRUE)
  gsub("\\\\", "", sub("^\\\\alias\\{(.*)\\}$", "\\1", lines))
})
index <- setNames(rep(names, lengths(aliases)), unlist(aliases))
options(
  downlit.package = "doorbell",
  downlit.attached = "doorbell",
  downlit.topic_index = index
)
links <- setNames(paste0(index, ".html"), names(index))
# tools::Rd2HTML() writes a whole help page. Keep what is under its title.
topics <- lapply(files, function(file) {
  html <- tempfile(fileext = ".html")
  tools::Rd2HTML(
    file,
    html,
    Links = links,
    Links2 = character(),
    stages = c("build", "render")
  )
  main <- xml2::xml_find_first(xml2::read_html(html), "//main")
  title <- xml2::xml_text(xml2::xml_find_first(main, "./h2"))
  xml2::xml_remove(xml2::xml_find_all(main, "./h2 | ./h2/preceding-sibling::*"))
  xml2::xml_remove(xml2::xml_find_all(main, "./h3[.='Description']"))
  xml2::xml_remove(xml2::xml_find_all(main, ".//img"))
  xml2::xml_set_name(xml2::xml_find_all(main, "./h3"), "h2")
  # The ids of arguments repeat between topics and headings.
  xml2::xml_set_attr(xml2::xml_find_all(main, ".//code[@id]"), "id", NULL)

  # A link to another package, such as ../../later/html/later.html.
  for (a in xml2::xml_find_all(main, ".//a[starts-with(@href, '../../')]")) {
    parts <- strsplit(xml2::xml_attr(a, "href"), "/")[[1]]
    url <- if (parts[[3]] == "doorbell") {
      parts[[5]]
    } else {
      sprintf("https://rdrr.io/pkg/%s/man/%s", parts[[3]], parts[[5]])
    }
    xml2::xml_set_attr(a, "href", url)
  }
  for (code in xml2::xml_find_all(main, ".//pre/code[@class='language-R']")) {
    text <- xml2::xml_text(code)
    text <- gsub("(^|\n)## (End\\()?(Don't show|Not run)[^\n]*", "", text)
    xml2::xml_set_text(code, trimws(text))
    xml2::xml_set_attr(code, "class", NULL)
    xml2::xml_set_attr(xml2::xml_parent(code), "class", "sourceCode r")
  }
  list(
    href = sub("\\.Rd$", ".html", basename(file)),
    title = title,
    html = paste(as.character(xml2::xml_children(main)), collapse = "\n")
  )
})
names(topics) <- names
reference <- lapply(config$reference, function(group) {
  items <- lapply(unique(index[unlist(group$contents)]), function(name) {
    topic <- topics[[name]]
    list(href = topic$href, title = name, desc = topic$title)
  })
  list(title = group$title, desc = group$desc, items = items)
})
for (topic in topics) {
  body <- tagList(tags$h1(topic$title), HTML(topic$html))
  # `raw_html` writes tables that Markdown can't express as HTML.
  code <- gsub('class="sourceCode r"', 'class="r"', topic$html, fixed = TRUE)
  md <- pandoc(code, "html", "gfm-raw_html")
  md <- gsub("\\]\\(([A-Za-z0-9._-]+)\\.html", "](\\1.md", md)
  md <- c(paste("#", topic$title), "", md)
  path <- file.path("reference", topic$href)
  write_page(path, topic$title, body, md, "Reference", reference)
}
body <- index_body("Reference", reference)
md <- index_md("Reference", reference)
write_page("reference/index.html", "Reference", body, md, "Reference")

# Guides -----------------------------------------------------------------------

articles <- lapply(config$articles, function(group) {
  list(
    title = group$title,
    items = lapply(group$contents, function(name) {
      files <- file.path("vignettes", paste0(name, c(".qmd", ".Rmd")))
      text <- read_text(files[file.exists(files)][[1]])
      parts <- regmatches(text, regexec("^---\n(.*?)\n---\n(.*)$", text))[[1]]
      about <- yaml::yaml.load(parts[[2]])
      list(
        href = paste0(basename(name), ".html"),
        title = about$title,
        desc = about$description,
        md = run_article(parts[[3]])
      )
    })
  )
})
guides <- unlist(lapply(articles, `[[`, "items"), recursive = FALSE)
for (i in seq_along(guides)) {
  guide <- guides[[i]]
  following <- if (i < length(guides)) guides[[i + 1]]
  body <- tagList(
    tags$h1(guide$title),
    tags$p(class = "lead", guide$desc),
    HTML(to_html(guide$md)),
    if (!is.null(following)) {
      tags$p(
        class = "next",
        "Next: ",
        tags$a(href = following$href, following$title)
      )
    }
  )
  md <- gsub("\\]\\(([a-z0-9_./-]+)\\.html", "](\\1.md", guide$md)
  md <- c(paste("#", guide$title), "", guide$desc, md)
  path <- file.path("articles", guide$href)
  write_page(path, guide$title, body, md, "Guides", articles)
}
body <- index_body("Guides", articles)
md <- index_md("Guides", articles)
write_page("articles/index.html", "Guides", body, md, "Guides")

# Examples ---------------------------------------------------------------------

# inst/examples/README.md groups the examples under its headings.
names <- list.files("inst/examples")
has_app <- file.exists(file.path("inst/examples", names, "app.R"))
names <- names[grepl("\\.R$", names) | has_app]
readme <- "inst/examples/README.md"
title <- setNames(rep("Examples", length(names)), names)
position <- setNames(seq_along(names), names)
if (file.exists(readme)) {
  lines <- readLines(readme, warn = FALSE)
  headings <- grep("^## ", lines)
  for (name in names) {
    at <- grep(paste0("(", name), lines, fixed = TRUE)
    at <- if (length(at) > 0) at else grep(name, lines, fixed = TRUE)
    over <- if (length(at) > 0) headings[headings < at[[1]]]
    title[[name]] <- if (length(over) > 0) {
      sub("^## ", "", lines[[max(over)]])
    } else {
      "More"
    }
    position[[name]] <- if (length(at) > 0) at[[1]] else Inf
  }
}
names <- names[order(position)]
examples <- lapply(unique(title[names]), function(group) {
  list(
    title = group,
    # An example is a script, or a folder with an app.R. The comment at the top of
    # the script describes it, and the part before "Rscript" is its summary.
    items = lapply(names[title[names] == group], function(name) {
      folder <- file.path("inst/examples", name)
      file <- if (dir.exists(folder)) file.path(folder, "app.R") else folder
      files <- if (dir.exists(folder)) {
        c("app.R", list.files(folder, "\\.(R|yml|toml)$", recursive = TRUE))
      }
      lines <- readLines(file, warn = FALSE)
      comment <- lines[cumsum(!startsWith(lines, "#")) == 0]
      comment <- sub("^# ?", "", comment)
      first <- comment[cumsum(!nzchar(comment)) == 0]
      list(
        href = paste0(sub("\\.R$", "", name), ".html"),
        title = name,
        desc = paste(first, collapse = " "),
        file = file,
        # A folder shows every file under its name.
        code = if (is.null(files)) {
          paste0("```r\n", paste(lines, collapse = "\n"), "\n```\n")
        } else {
          code <- vapply(file.path(folder, unique(files)), read_text, "")
          type <- sub("^R$", "r", tools::file_ext(unique(files)))
          sprintf("## %s\n\n```%s\n%s\n```\n", unique(files), type, code)
        }
      )
    })
  )
})
for (example in unlist(lapply(examples, `[[`, "items"), recursive = FALSE)) {
  source <- paste0(repo, "/tree/main/", sub("/app.R$", "", example$file))
  code <- paste(example$code, collapse = "\n")
  body <- tagList(
    tags$h1(example$title),
    tags$p(class = "lead", example$desc),
    HTML(to_html(code)),
    tags$p(tags$a(href = source, "View on GitHub"))
  )
  md <- c(paste("#", example$title), "", example$desc, "", code)
  path <- file.path("examples", example$href)
  write_page(path, example$title, body, md, "Examples", examples)
}
body <- index_body("Examples", examples)
md <- index_md("Examples", examples)
write_page("examples/index.html", "Examples", body, md, "Examples")

# Home and news ----------------------------------------------------------------

# The first row of the table under "Speed" in README.md, as bars.
readme <- read_text("README.md")
html <- to_html(gsub(config$url, "", readme, fixed = TRUE))
table <- xml2::xml_find_first(xml2::read_html(html), "//table")
text <- \(path) xml2::xml_text(xml2::xml_find_all(table, path))
names <- text(".//tr[1]/th")
values <- text(".//tbody/tr[1]/td")
number <- as.numeric(gsub(",", "", values[-1]))
speed <- tags$figure(
  class = "speed",
  tags$figcaption(paste0(values[[1]], ", requests per second")),
  Map(
    function(name, value, width) {
      tags$div(
        tags$span(name),
        tags$b(style = sprintf("width: %.0f%%", width)),
        tags$span(value)
      )
    },
    names[-1],
    values[-1],
    55 * number / max(number)
  )
)

hello <- c(
  "```r",
  "library(doorbell)",
  "",
  "router() |>",
  '  route_get("/", "Hello") |>',
  '  route_get("/cars", \\() mtcars, cache = 60) |>',
  '  route_get("/users/{id}", \\(req) list(id = req$params$id)) |>',
  "  serve(port = 8080)",
  "```"
)
hero <- tags$div(
  class = "hero",
  tags$div(
    tags$h1(config$home$title),
    tags$p(class = "lead", config$home$description),
    tags$p(
      tags$a(
        class = "btn",
        href = "articles/handlers.html",
        "Get started"
      ),
      tags$a(
        class = "btn",
        `data-variant` = "outline",
        href = "examples/index.html",
        "See examples"
      )
    )
  ),
  tags$div(HTML(to_html(paste(hello, collapse = "\n"))), speed)
)
# The first screen replaces the title and the first paragraph.
html <- sub("^.*?</h1>\\s*<p>.*?</p>", "", html, perl = FALSE)
write_page("index.html", "doorbell", tagList(hero, HTML(html)), readme)

news <- read_text("NEWS.md")
html <- gsub("(</?h)1", "\\12", gsub("(</?h)2", "\\13", to_html(news)))
body <- tagList(tags$h1("News"), HTML(html))
write_page("news.html", "News", body, news, "News")

list_links <- function(title, groups, folder) {
  prefix <- paste0(config$url, folder, "/")
  items <- unlist(lapply(groups, `[[`, "items"), recursive = FALSE)
  index_md(title, list(list(title = title, items = items)), prefix)[-(1:2)]
}
text <- c(
  read_text("README.md"),
  "",
  list_links("Guides", articles, "articles"),
  "",
  list_links("Reference", reference, "reference"),
  "",
  list_links("Example apps", examples, "examples")
)
write_text(text, file.path(out, "llms.txt"))

yyjsonr::write_json_file(
  search_index,
  file.path(out, "search.json"),
  auto_unbox = TRUE
)

# Checks -----------------------------------------------------------------------

files <- list.files(out, "\\.html$", recursive = TRUE)
pages <- lapply(file.path(out, files), xml2::read_html)
ids <- lapply(pages, \(x) xml2::xml_text(xml2::xml_find_all(x, "//@id")))
names(ids) <- files
broken <- character()
for (i in seq_along(files)) {
  links <- xml2::xml_find_all(pages[[i]], "//@href | //@src")
  links <- unique(xml2::xml_text(links))
  for (link in links[!grepl("^([a-z]+:|//)", links)]) {
    path <- sub("[?#].*$", "", link)
    id <- if (grepl("#", link)) sub("^[^#]*#", "", link) else ""
    target <- if (nzchar(path)) {
      parts <- strsplit(file.path(dirname(files[[i]]), path), "/")[[1]]
      parts <- parts[parts != "."]
      while (length(up <- which(parts == "..")) > 0) {
        parts <- parts[-c(up[[1]] - 1, up[[1]])]
      }
      paste(parts, collapse = "/")
    } else {
      files[[i]]
    }
    ok <- file.exists(file.path(out, target)) &&
      (!nzchar(id) || id %in% ids[[target]])
    if (!ok) {
      broken <- c(broken, paste(files[[i]], "->", link))
    }
  }
}
if (length(broken) > 0) {
  stop("Broken links:\n", paste(broken, collapse = "\n"))
}

message("Built ", out, " with ", length(search_index), " sections.")
