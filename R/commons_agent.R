source(here::here("R", "live_session.R"))
source(here::here("R", "headline_history.R"))

# The chat as a commons agent (https://posit-dev.github.io/commons/). commons
# supplies the things this repo used to hand-build for the chat: a sandboxed R
# session, plots in the conversation, and a marker on every answer saying
# whether it came from trusted code or from code the model wrote. What it is
# given is this repo's, and the same the report runner gets:
#
#   data       the frozen snapshot, described by data-dict.yaml
#   measures   the house recipes, unchanged
#   context    the approved directives and the latest headlines, as
#              instructions, because they apply to every question
#
# Pending feedback never reaches it: live_context_prompt() reads only the
# approved archive.

# The recipes as commons measures. Each closes over the snapshot rather than
# reading it back from DuckDB, so a measure gets exactly the table, cutoff
# attribute included, that the recipes' guards check. The grouping choices are
# the entry-assigned columns only: the recipes refuse the others, and an enum
# keeps the model from asking.
funnel_measures <- function(snapshot) {
  require_snapshot(snapshot)
  entry_dimension <- function(description) {
    ellmer::type_enum(c("channel", "company_size", "region"), description, required = FALSE)
  }
  window <- ellmer::type_integer(paste(
    "Measure every lead over this many days from entry, and only leads observed",
    "that long. 30 is the equal-window comparison. Omit for wins known at the cutoff, which",
    "are not comparable across cohorts of different ages."
  ), required = FALSE)

  list(
    commons::measure(
      "cohort_conversion",
      paste(
        "Entry-to-won conversion by monthly entry cohort, complete months only,",
        "with each cohort's denominator and observed share."
      ),
      function(within_days = NULL) {
        cohort_conversion(snapshot, within_days = within_days, as_of = require_snapshot(snapshot))
      },
      arguments = list(within_days = window),
      title = "Conversion by entry cohort"
    ),
    commons::measure(
      "conversion_by",
      "Entry-to-won conversion overall or by one entry-assigned dimension, with its denominator.",
      function(by = NULL, within_days = NULL) {
        conversion_by(snapshot, by = by, within_days = within_days)
      },
      arguments = list(by = entry_dimension("Group by this. Omit for the whole funnel."), within_days = window),
      title = "Conversion"
    ),
    commons::measure(
      "median_days_to",
      paste(
        "Median days from entry to a stage over leads whose dates for it were",
        "recorded, not backfilled, with how many were excluded."
      ),
      function(stage = "won", by = NULL) median_days_to(snapshot, stage = stage, by = by),
      arguments = list(
        stage = ellmer::type_enum(c("won", "opportunity", "qualified"), "The stage.", required = FALSE),
        by = entry_dimension("Group by this. Omit for the whole funnel.")
      ),
      title = "Median days to a stage"
    ),
    commons::measure(
      "stage_funnel",
      "Leads that had reached each stage by the cutoff. Milestones, so the stages overlap.",
      function(by = NULL) stage_funnel(snapshot, by = by),
      arguments = list(by = entry_dimension("Group by this. Omit for the whole funnel.")),
      title = "Stage funnel"
    ),
    commons::measure(
      "campaign_reach",
      "Touches and won touches per campaign. Touches, not leads: one lead can touch several campaigns.",
      function() campaign_reach(snapshot),
      title = "Campaign reach"
    )
  )
}

# Everything the agent should hold in every conversation. The data's meaning is
# not here: commons reads it from the dictionary.
chat_instructions <- function(board, snapshot, latest) {
  paste(
    paste(
      "You answer questions about ChickenCloud's lead funnel for the people who",
      "receive its weekly report. ChickenCloud is a B2B SaaS company. The data is",
      "the frozen snapshot the report used, cut off at", paste0(require_snapshot(snapshot), ".")
    ),
    "",
    live_context_prompt(board, snapshot),
    "",
    headline_report_prompt(latest),
    "",
    "HOW TO ANSWER",
    "- Say what each number is: a count, or a rate over which window and which",
    "  denominator.",
    "- When asked about a headline, start from its evidence table and its code.",
    "  Verify or extend it, and say plainly if it does not hold up.",
    "- Prefer a clearly stated null result to an overclaim. If the snapshot cannot",
    "  support an answer, say so and why.",
    "- When asked for code the reader can run, give plain dplyr against `snapshot`,",
    "  spelling out what a measure did: the reader has the snapshot pin and dplyr,",
    "  not the house recipes.",
    "- Nothing after the cutoff is known. Do not imply that it is.",
    sep = "\n"
  )
}

# The snapshot is handed over as a plain data frame: DuckDB has no use for the
# cutoff attribute, and the dictionary carries the cutoff as a column.
inbox_commons <- function(snapshot, board, latest) {
  commons::commons(
    data_sources = commons::data_source(
      snapshot = as.data.frame(snapshot),
      dictionary = here::here(LIVE_DICTIONARY)
    ),
    semantic_layer = commons::semantic_layer(funnel_measures(snapshot)),
    instructions = chat_instructions(board, snapshot, latest)
  )
}
