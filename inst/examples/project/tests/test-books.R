test_that("a member borrows and returns a book", {
  server <- local_library()

  lent <- ask(server, "/books/2/lend", "POST", list(member = 2))
  expect_equal(lent$status, 200)
  expect_equal(lent$body$lent_to, 2)
  expect_equal(ask(server, "/members/2/books")$body$title, "Dracula")

  again <- ask(server, "/books/2/lend", "POST", list(member = 1))
  expect_equal(again$status, 409)

  expect_equal(ask(server, "/books/2/return", "POST")$status, 200)
  expect_length(ask(server, "/members/2/books")$body, 0)
})

test_that("mistakes get an answer that explains them", {
  server <- local_library()
  expect_equal(ask(server, "/books/9")$body$error, "No such book")
  expect_equal(ask(server, "/books/2/lend", "POST")$status, 422)
  expect_equal(
    ask(server, "/books/2/lend", "POST", list(member = 9))$status,
    404
  )
})
