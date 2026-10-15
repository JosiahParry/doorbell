# Summarise a profile written by bench/server.R:
#   Rscript bench/profile.R out.prof
args <- commandArgs(trailingOnly = TRUE)
s <- summaryRprof(args[[1]])
print(head(s$by.total, 30))
print(head(s$by.self, 20))
