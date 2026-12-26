# An app in several files, with tests and a file for deployment.
#
#   app.R          connects to the database and starts the app
#   R/app.R        puts the routers together
#   R/books.R      the routes under /books
#   R/members.R    the routes under /members
#   tests/         tests that send requests to the app
#   _server.yml    tells a hosting platform how to start the app
#
# Copy the folder and go to it:
#
#   cp -r "$(Rscript -e 'cat(system.file("examples/project", package = "doorbell"))')" library
#   cd library
#
# Then run the app, or its tests:
#
#   Rscript app.R
#   Rscript -e 'testthat::test_dir("tests")'
#
#   curl localhost:8080/books
#   curl localhost:8080/members/1/books
#   curl -X POST localhost:8080/books/2/lend -H 'content-type: application/json' \
#     -d '{"member": 1}'
#
# The packages: install.packages(c("DBI", "RSQLite", "curl", "testthat", "withr")).

library(doorbell)

for (file in list.files("R", full.names = TRUE)) {
  source(file, local = TRUE)
}

db <- connect_db(Sys.getenv("LIBRARY_DB", ":memory:"))
app <- create_app(db)

serve(app, port = 8080)
