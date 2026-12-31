# paths.R -- look up data locations so scripts never hard-code absolute paths.
#
#   source(file.path(Sys.getenv("REPO"), "scripts/lib/paths.R"))
#   out <- path_for("results", "m01_qc", run_id)
#
# Keys come from Sys.getenv("INVESTIGATION_PATHS") if set; otherwise from
# config/paths.tsv, with config/paths.local.tsv (untracked, this machine only)
# overriding it key by key. Relative paths start at the repository root, found
# from this file's own location when it is sourced. Base R only.

.paths_root <- local({
  here <- NULL
  for (i in seq_len(sys.nframe())) {
    f <- get0("ofile", envir = sys.frame(i), inherits = FALSE)
    if (is.character(f)) here <- f
  }
  if (is.null(here)) stop("load paths.R with source()")
  normalizePath(file.path(dirname(here), "..", ".."))
})

paths_files <- function() {
  env <- Sys.getenv("INVESTIGATION_PATHS")
  if (nzchar(env)) return(env)
  f <- file.path(.paths_root, "config", c("paths.local.tsv", "paths.tsv"))
  f[file.exists(f)]
}

.paths_absolute <- function(p) {
  if (!startsWith(p, "/")) p <- file.path(.paths_root, p)
  out <- character()
  for (part in strsplit(p, "/+")[[1]]) {
    if (part %in% c("", ".")) next
    out <- if (part == "..") utils::head(out, -1) else c(out, part)
  }
  paste0("/", paste(out, collapse = "/"))
}

path_for <- function(key, ...) {
  for (f in paths_files()) {
    tab <- utils::read.delim(f, comment.char = "#", colClasses = "character", quote = "")
    hit <- tab$path[tab$key == key]
    if (length(hit) > 1) stop("Duplicated path key '", key, "' in ", f)
    if (length(hit) == 1) return(file.path(.paths_absolute(hit), ...))
  }
  stop("Unknown path key '", key, "' in ", paste(paths_files(), collapse = ", "))
}
