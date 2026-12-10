source(here::here("R", "live_report.R"))
source(here::here("R", "context_archive.R"))

# What the report runner and the chat app share: where the sandboxed R session
# is, how a snapshot is handed to it, and what the model is told about the data
# and the approved context. Two agents warned differently about the same traps
# would be two AI systems; the point is that there is one. What the data means
# comes from data-dict.yaml, which the chat hands to commons as it is and the
# runner reads through live_dictionary_prompt() below.

LIVE_DICTIONARY <- "data-dict.yaml"

# deploy.R bundles the Linux release under bin/mcp-console/ for Connect: the
# binary in bin/, its sandbox helpers in libexec/ beside it. Locally that is
# the wrong architecture, so it is used only if it runs. `uv tool install`
# puts a copy in ~/.local/bin, which a render or Shiny process often does not
# have on PATH.
live_console_binary <- function() {
  bundled <- here::here("bin", "mcp-console", "bin", "mcp-console")
  if (file.exists(bundled)) {
    # A deployed bundle does not keep execute bits, and the console starts its
    # sandbox through the helpers in libexec/.
    helpers <- list.files(here::here("bin", "mcp-console", "libexec"), full.names = TRUE)
    for (file in c(bundled, helpers)) {
      if (file.access(file, mode = 1L) != 0L) Sys.chmod(file, "0755")
    }
    runs <- suppressWarnings(system2(bundled, "--version", stdout = FALSE, stderr = FALSE))
    if (identical(runs, 0L)) return(bundled)
  }
  found <- Sys.which("mcp-console")[[1]]
  if (nzchar(found)) return(found)
  fallback <- path.expand("~/.local/bin/mcp-console")
  if (file.exists(fallback)) return(fallback)
  stop(
    "mcp-console not found. Install it with:\n",
    "  uv tool install mcp-console",
    call. = FALSE
  )
}

# The house recipes as one file the sandbox can source on its own. recipes.R
# pulls in snapshot.R through here::here(), which has no project to find inside
# the sandbox, so the two are concatenated and INBOX_AS_OF is set from the
# snapshot itself. The recipes are copied, not rewritten: the model computes
# with exactly the functions the business uses.
live_recipes_source <- function(snapshot) {
  recipes <- readLines(here::here("R", "recipes.R"))
  recipes <- recipes[!grepl("source(here::here(", recipes, fixed = TRUE)]
  c(
    "# The house recipes and the snapshot contract, copied from the report's",
    "# repository for this session. source(\"recipes.R\") and use them as they are.",
    sprintf("INBOX_AS_OF <- as.Date(\"%s\")", require_snapshot(snapshot)),
    "",
    readLines(here::here("R", "snapshot.R")),
    "",
    recipes
  )
}

# mcp-console's sandbox profile. "workspace" lets the worker write inside its
# project, the scratch directory below, and nowhere else. INBOX_CONSOLE_SANDBOX
# overrides it for experiments; the values are mcp-console's own ("read_only"
# leaves the model unable to save its evidence).
live_console_sandbox <- function() {
  Sys.getenv("INBOX_CONSOLE_SANDBOX", "workspace")
}

# The console's project is this directory, so the workspace it may write to is
# this and not the repository, and saved tables land where the caller can read
# them back.
live_console_scratch <- function(snapshot) {
  dir <- tempfile("inbox-console-")
  dir.create(dir, recursive = TRUE)
  saveRDS(snapshot, file.path(dir, "snapshot.rds"))
  writeLines(live_recipes_source(snapshot), file.path(dir, "recipes.R"))
  list(dir = dir)
}

# The whole configuration, spelled out, so no config file on the host changes
# what an unattended run can do. Only R is offered: the recipes are R, and a
# second language is a second way to compute a number differently. R is this
# installation with its installed packages, which on Connect are the bundle's:
# resolution "disabled" keeps the console from fetching packages on a schedule,
# and R_LIBS hands the worker the library this process already uses.
#
# Both profiles still allow reads anywhere on the host, so the worker is denied
# the paths that would undo the snapshot or hand it a credential: everything
# in the project except renv/ and bin/ (the full cohort with won_eventually, the
# generator that rebuilds it, figures locked from it, any folder board with
# pending feedback, .Renviron), the pins caches, and the per-user .Renviron
# and rsconnect registry. The worker needs none of it: its snapshot and recipes
# are in the scratch directory. And it starts from an empty environment without
# R's startup files, so the API keys this process holds never reach code the
# model wrote.
live_console_denied_paths <- function() {
  root <- inbox_root()
  project <- list.files(root, all.files = TRUE, no.. = TRUE)
  board <- inbox_board_path()
  paths <- c(
    # bin/ stays readable: on Connect it holds the bundled mcp-console, whose
    # Linux sandbox has to see its own binary and helpers to start the worker.
    file.path(root, setdiff(project, c("renv", "bin"))),
    # A board folder kept outside the project.
    if (!identical(board, "connect")) board,
    # Every place pins caches a board's files: tempdir() on Connect, then the
    # override, then the per-user cache on macOS and Linux.
    file.path(tempdir(), "pins"), Sys.getenv("PINS_CACHE_DIR"),
    if (nzchar(Sys.getenv("XDG_CACHE_HOME"))) file.path(Sys.getenv("XDG_CACHE_HOME"), "pins"),
    path.expand(c("~/Library/Caches/pins", "~/.cache/pins")),
    # Where keys live outside the process environment.
    path.expand("~/.Renviron"), tools::R_user_dir("rsconnect", "config")
  )
  paths <- paths[nzchar(paths)]
  unique(normalizePath(paths[file.exists(paths)], mustWork = TRUE))
}

live_console_environment <- function() {
  keep <- Sys.getenv(c("PATH", "HOME", "LANG", "TZ"), unset = NA)
  c(
    as.list(keep[!is.na(keep) & nzchar(keep)]),
    list(R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep))
  )
}

live_console_config <- function(sandbox = live_console_sandbox()) {
  mcp.console::ConsoleConfig(
    languages = "r",
    r = list(executable = file.path(R.home("bin"), "R"), resolution = "disabled", vanilla = TRUE),
    sandbox = list(profile = sandbox, filesystem = list(deny = live_console_denied_paths())),
    inherit_environment = FALSE,
    environment = live_console_environment()
  )
}

live_console_tools <- function(scratch, binary = live_console_binary(),
                               config = live_console_config()) {
  tools <- mcp.console::console_tools(config = config, project = scratch$dir, path = binary)
  if (!length(tools)) stop("The console exposed no tools.", call. = FALSE)
  tools
}

# Progress lines for the process log. knitr's message = FALSE swallows
# message(). stderr bypasses knitr, so on Connect this is what the job log
# shows while a run is in progress.
live_log <- function(...) {
  cat(format(Sys.time(), "%H:%M:%S"), paste0(..., collapse = ""), "\n", file = stderr())
}

# A tool result's value as text. mcp-console returns its output as content
# objects rather than a string, and format() on those prints the class.
live_result_text <- function(value) {
  if (S7::S7_inherits(value, ellmer::ContentText)) return(value@text)
  if (is.list(value) && !is.data.frame(value)) {
    return(paste(vapply(value, live_result_text, character(1)), collapse = " "))
  }
  if (S7::S7_inherits(value, ellmer::Content)) return(paste0("<", class(value)[[1]], ">"))
  paste(format(value), collapse = " ")
}

# The conversation as clipped text. A run that ends without a report is read
# back from this.
live_transcript <- function(turns, width = 300L) {
  clip <- function(x) {
    x <- gsub("\\s+", " ", live_result_text(x))
    if (nchar(x) > width) paste0(substr(x, 1, width), " ...") else x
  }
  lines <- character()
  for (turn in turns) {
    for (content in turn@contents) {
      line <- if (S7::S7_inherits(content, ellmer::ContentToolRequest)) {
        arguments <- tryCatch(
          jsonlite::toJSON(content@arguments, auto_unbox = TRUE),
          error = function(e) "<arguments>"
        )
        paste0("[", turn@role, "] call ", content@name, "(", clip(arguments), ")")
      } else if (S7::S7_inherits(content, ellmer::ContentToolResult)) {
        if (!is.null(content@error)) {
          error <- if (inherits(content@error, "condition")) conditionMessage(content@error) else content@error
          paste0("[tool] ", content@request@name, " ERROR: ", clip(error))
        } else {
          paste0("[tool] ", content@request@name, " -> ", clip(content@value))
        }
      } else if (S7::S7_inherits(content, ellmer::ContentText)) {
        paste0("[", turn@role, "] ", clip(content@text))
      } else {
        paste0("[", turn@role, "] <", class(content)[[1]], ">")
      }
      lines <- c(lines, line)
    }
  }
  lines
}

live_snapshot_prompt <- function() {
  paste(
    "You have a sandboxed R session. `snapshot.rds` in the working directory is a",
    "point-in-time view of the lead funnel: one row per lead, with entry and stage",
    "dates, durations, and dimensions assigned at entry. Start every session with",
    "`snapshot <- readRDS(\"snapshot.rds\"); source(\"recipes.R\")`.",
    "",
    "HOUSE RECIPES",
    "recipes.R holds the five functions the business uses for the questions it",
    "asks most. Use them for any conversion, duration, funnel or campaign figure,",
    "so that your numbers are computed the way everyone else's are. Each reports",
    "its own denominator; read it.",
    "- cohort_conversion(snapshot, within_days = NULL, complete_months_only = TRUE):",
    "  entry-to-won conversion by monthly entry cohort. within_days = 30 gives the",
    "  equal-window comparison the approved rule asks for; NULL is wins known at",
    "  the cutoff, which is not comparable across cohorts of different ages.",
    "- conversion_by(snapshot, by = NULL, within_days = NULL): the same, grouped by",
    "  an entry-assigned dimension such as channel, company_size or region.",
    "- median_days_to(snapshot, stage = \"won\", by = NULL): median days from entry",
    "  to a stage, honouring the use_for_time_* flags, with the excluded count.",
    "- stage_funnel(snapshot, by = NULL): leads that had reached each stage at the",
    "  cutoff, long format.",
    "- campaign_reach(snapshot): touches per campaign. Touches, not leads.",
    "Grouping by a late_* column or by campaigns is refused on purpose; the error",
    "explains why. Anything the recipes do not cover you compute in plain dplyr,",
    "with the same care about denominators.",
    sep = "\n"
  )
}

# data-dict.yaml as prompt text, for the runner. The chat hands the same file to
# commons, which searches it; a scheduled run has no one to ask, so it gets the
# whole dictionary up front. Columns, the 30-day filters, and the
# glossary, which is where the data's traps are named.
live_dictionary_prompt <- function(path = here::here(LIVE_DICTIONARY)) {
  dict <- yaml::read_yaml(path)
  squish <- function(x) trimws(gsub("\\s+", " ", x))
  table <- dict$tables[[1]]
  columns <- vapply(table$columns, function(column) {
    values <- column$values
    if (!is.null(values)) {
      values <- if (is.null(names(values))) unlist(values) else names(values)
      values <- paste0(" One of: ", paste(values, collapse = ", "), ".")
    }
    paste0("- ", column$name, " (", column$type, "): ",
      squish(column$description %||% ""), values %||% "")
  }, character(1))
  definitions <- vapply(table$definitions %||% list(), function(definition) {
    paste0("- ", definition$name, " = ", squish(definition$expr), "\n  ",
      squish(definition$description))
  }, character(1))
  glossary <- vapply(names(dict$glossary), function(term) {
    paste0("- ", term, ": ", squish(dict$glossary[[term]]))
  }, character(1))
  paste(c(
    "THE DATA (from data-dict.yaml, the dictionary the chat app uses too)",
    squish(dict$description), squish(dict$details), "",
    paste0("COLUMNS OF `", table$name, "`"), columns, "",
    "DEFINITIONS (SQL over those columns; compute the same thing in dplyr)",
    definitions, "",
    "TERMS, AND WHAT THE DATA WILL DO TO YOU IF YOU ARE CARELESS",
    glossary
  ), collapse = "\n")
}

# The approved context, phrased for a prompt. context_archive() is the one
# place that decides what the model may know, so pending feedback never appears
# here. A board with no guidance yet contributes nothing.
live_context_prompt <- function(board, snapshot) {
  if (!pins::pin_exists(board, GUIDANCE_PIN)) {
    return("APPROVED DIRECTIVES\nNone yet.")
  }
  archive <- context_archive(board, snapshot)
  definitions <- vapply(names(archive$definitions), function(name) {
    paste0("- ", name, ": ", archive$definitions[[name]])
  }, character(1))
  directives <- if (length(archive$rules)) {
    vapply(archive$rules, function(rule) paste0("- ", rule$text), character(1))
  } else {
    "None yet."
  }
  paste(c(
    "DEFINITIONS", definitions, "",
    "APPROVED DIRECTIVES",
    if (length(archive$rules)) {
      "Reviewers of earlier reports approved these corrections as standing directives. Follow them."
    },
    directives
  ), collapse = "\n")
}
