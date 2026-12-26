#' Read and write other formats
#'
#' `register_content_type()` tells doorbell how to turn a body with a
#' `Content-Type` into an R object, how to turn an R object into one, or both.
#' doorbell uses your functions before its own ones for JSON, forms, text and
#' HTML.
#'
#' `deserialize` makes `req$body` of a [request]. If it fails, the client gets a
#' 400 response.
#'
#' `serialize` makes the body of a [response()] with that `content_type`.
#' doorbell doesn't call it for text and raw vectors, which are a body already.
#'
#' @inheritParams route
#' @param content_type Character vector. Types such as `"application/yaml"`.
#' @param serialize Function. Receives an R object, and returns text or a raw
#'   vector.
#' @param deserialize Function. Receives the body as a raw vector, and returns
#'   an R object.
#' @return The router, with the type added.
#' @examples
#' router() |>
#'   register_content_type(
#'     "text/csv",
#'     serialize = \(x) utils::capture.output(utils::write.csv(x)),
#'     deserialize = \(bytes) utils::read.csv(text = rawToChar(bytes))
#'   ) |>
#'   route_get("/cars", \() response(mtcars, content_type = "text/csv")) |>
#'   route_post("/rows", \(req) nrow(req$body))
#' @export
register_content_type <- function(
  router,
  content_type,
  serialize = NULL,
  deserialize = NULL
) {
  check_router(router)
  check_character(content_type)
  types <- media_type(content_type)
  if (length(types) == 0 || !all(grepl("^[^/ ]+/[^/ ]+$", types))) {
    cli::cli_abort(
      "{.arg content_type} must have types such as {.val application/yaml}."
    )
  }
  check_function(serialize, allow_null = TRUE)
  check_function(deserialize, allow_null = TRUE)
  if (is.null(serialize) && is.null(deserialize)) {
    cli::cli_abort("Set {.arg serialize}, {.arg deserialize} or both.")
  }
  given <- list(serialize = serialize, deserialize = deserialize)
  given <- given[!vapply(given, is.null, NA)]
  new <- set_names(rep(list(given), length(types)), types)
  router$content_types <- merge_types(router$content_types, new)
  router
}

# An inner router can add a reader to a type whose writer is in the outer one.
merge_types <- function(outer, inner) {
  for (type in names(inner)) {
    outer[[type]] <- merge_values(outer[[type]], inner[[type]])
  }
  outer
}

# The lowercase type without its charset. Matching text costs more than
# writing a small JSON body, so the usual types skip it.
media_type <- function(x) {
  if (identical(x, "application/json")) {
    return(x)
  }
  if (identical(x, html_type)) {
    return("text/html")
  }
  tolower(gsub("^\\s+|\\s*(;.*)?$", "", x))
}

is_json_type <- function(type) {
  identical(type, "application/json") ||
    grepl("^application/(.+\\+)?json$", type)
}

header_type <- function(headers) {
  if (length(headers) == 0L) {
    return(NULL)
  }
  usual <- .subset2(headers, "Content-Type")
  if (!is.null(usual)) {
    return(usual)
  }
  i <- match("content-type", tolower(names(headers)))
  if (is.na(i)) NULL else headers[[i]]
}

encode_response <- function(x, types = list()) {
  if (is.list(x$body)) {
    x$body <- encode_body(x$body, x$headers, types)
  }
  x
}

# Turn an object in the body into text or bytes. The other list is a file.
encode_body <- function(body, headers, types) {
  if (!is.object(body)) {
    return(body)
  }
  object <- .subset2(body, "object")
  # The usual case.
  type <- .subset2(headers, "Content-Type")
  if (length(types) == 0L && identical(type, "application/json")) {
    return(write_json(object))
  }
  type <- media_type(header_type(headers) %||% "")
  serialize <- types[[type]]$serialize
  if (is.null(serialize)) {
    serialize <- if (is_json_type(type)) {
      write_json
    } else if (type == "text/html") {
      \(x) paste(as.character(x), collapse = "\n")
    } else {
      cli::cli_abort(c(
        "Can't write {.obj_type_friendly {object}} as {.val {type}}.",
        i = "Add a serializer with {.fn register_content_type}."
      ))
    }
  }
  body <- serialize(object)
  if (!is.character(body) && !is.raw(body)) {
    cli::cli_abort(
      "The serializer for {.val {type}} must return text or a raw vector, not
       {.obj_type_friendly {body}}."
    )
  }
  body
}

write_json <- function(x) {
  if (!suits_json(x)) {
    x <- prepare_json(x)
  }
  json <- yyjsonr::write_json_raw(x, opts = list(auto_unbox = TRUE))
  # yyjsonr includes the C string's final NUL.
  n <- length(json)
  if (n > 0 && json[[n]] == 0) json[seq_len(n - 1L)] else json
}

json_types <- c(
  "NULL",
  "logical",
  "integer",
  "double",
  "character",
  "raw",
  "list"
)

# yyjsonr needs UTF-8, plain vectors for one-dimensional arrays, and a list for
# a data frame without columns. `whole` is what the handler returned.
prepare_json <- function(x, whole = x) {
  force(whole)
  if (inherits(x, "POSIXlt")) {
    x <- as.POSIXct(x)
  }
  if (!typeof(x) %in% json_types) {
    part <- if (!identical(x, whole)) {
      cli::format_inline("It contains {.obj_type_friendly {x}}.")
    }
    cli::cli_abort(
      c(
        "Can't write {.obj_type_friendly {whole}} as JSON.",
        x = part,
        i = "Return text, a data frame or a list of plain values."
      ),
      call = NULL
    )
  }
  if (is.data.frame(x) && length(x) == 0) {
    return(list())
  }
  if (!is.null(names(x))) {
    names(x) <- enc2utf8(names(x))
  }
  if (is.factor(x)) {
    levels(x) <- enc2utf8(levels(x))
  }
  if (is.character(x)) {
    x <- enc2utf8(x)
  }
  if (length(dim(x)) == 1) {
    x <- set_names(as.vector(x), names(x))
  }
  if (is.list(x)) {
    attributes <- attributes(x)
    x <- lapply(x, prepare_json, whole = whole)
    attributes(x) <- attributes
  }
  x
}

decode_body <- function(ptr, types) {
  bytes <- ptr$body()
  if (length(bytes) == 0) {
    return(NULL)
  }
  content_type <- ptr$header("content-type") %||% ""
  type <- media_type(content_type)
  refuse <- function(text) abort_request(400L, paste0("The body ", text, "\n"))
  deserialize <- types[[type]]$deserialize
  if (!is.null(deserialize)) {
    tryCatch(deserialize(bytes), error = function(e) {
      if (inherits(e, "doorbell_abort")) {
        stop(e)
      }
      # The mistake may be in the function, not in the body.
      message("doorbell: can't read ", type, ": ", conditionMessage(e))
      refuse(paste("is not valid", type))
    })
  } else if (is_json_type(type)) {
    if (nests_deeper(bytes, 500L)) {
      refuse("nests too deeply")
    }
    tryCatch(
      yyjsonr::read_json_raw(bytes),
      error = \(e) refuse("is not valid JSON")
    )
  } else if (type == "application/x-www-form-urlencoded") {
    tryCatch(parse_form_body(bytes), error = \(e) refuse("is not a valid form"))
  } else if (type == "multipart/form-data") {
    parts <- tryCatch(
      parse_multipart(bytes, content_type),
      error = \(e) refuse("is not a valid form")
    )
    values <- lapply(parts, function(part) {
      if (is.null(part$filename)) {
        return(decode_text(part$content))
      }
      list(
        name = part$filename,
        type = part$media_type %||% "application/octet-stream",
        content = part$content
      )
    })
    fields <- vapply(parts, `[[`, "", "field")
    groups <- split(values, factor(fields, unique(fields)))
    lapply(groups, function(group) {
      if (all(vapply(group, is.character, NA))) {
        unlist(group)
      } else if (length(group) == 1) {
        group[[1]]
      } else {
        group
      }
    })
  } else if (startsWith(type, "text/")) {
    decode_text(bytes)
  } else {
    bytes
  }
}

decode_text <- function(bytes) {
  text <- if (any(bytes == 0)) NA else rawToChar(bytes)
  if (is.na(text) || !validUTF8(text)) {
    abort_request(400L, "The body is not UTF-8 text\n")
  }
  Encoding(text) <- "UTF-8"
  text
}
