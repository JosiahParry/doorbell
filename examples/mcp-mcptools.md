# mcp-mcptools.R

The MCP server from the mcptools package, on doorbell. mcptools handles the protocol, and doorbell takes the place of httpuv.

```r
# The MCP server from the mcptools package, on doorbell. mcptools handles the
# protocol, and doorbell takes the place of httpuv.
#
#   Rscript -e 'source(system.file("examples/mcp-mcptools.R", package = "doorbell"))'
#
# Then connect a client to http://127.0.0.1:8080. From another R session:
#
#   config <- tempfile(fileext = ".json")
#   writeLines(
#     '{"mcpServers": {"cars": {"type": "http", "url": "http://127.0.0.1:8080"}}}',
#     config
#   )
#   mcptools::mcp_tools(config)
#
# mcptools has no sign-in, and its server is the whole app. For a token, or for
# other routes next to the tools, see mcp.R.
#
# The packages: install.packages(c("ellmer", "mcptools")).

library(doorbell)
library(ellmer)

# mcptools calls httpuv::startServer(), so change httpuv itself.
mask_httpuv("httpuv")

count_cars <- tool(
  \(cylinders) sum(mtcars$cyl == cylinders),
  name = "count_cars",
  description = "Count the cars with this many cylinders.",
  arguments = list(cylinders = type_integer("4, 6, or 8."))
)

mcptools::mcp_server(list(count_cars), type = "http", session_tools = FALSE)
```

