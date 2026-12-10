# Inbox Insights with ellmer and Posit Connect

The proof of concept behind the [posit::conf(2026)](https://conf.posit.co/) talk of the same name.

**Talk Abstract:** A demonstration of how to build a reliable workflow for automated metric 
reporting using AI agents when you don't have access to a formal context management system. 
The talk details a system designed to prevent AI analysis errors by providing the agent 
with a context archive, including data dictionaries, business logic through prewritten 
'house recipe' functions, the [commons](https://posit-dev.github.io/commons/) package to turn 
those into trusted calculations for the chat agent, and [MCP Console](https://github.com/posit-dev/mcp-console) for safe, unsupervised code execution. Included 
is a walkthrough of the complete lifecycle: generating an automated report via R Markdown, 
utilizing a feedback app to correct AI interpretations of data, and providing stakeholders 
with a Shiny-based chat application for deeper investigation. The entire workflow is 
orchestrated and scheduled using Posit Connect to ensure consistent delivery of business-critical 
insights.

**When this fits:** There are many ways to give an agent context, and many
tools now ship with formal context management built in. This project assumes
you have none of that infrastructure: no catalog, no warehouse semantic
layer, no central owner of definitions. It shows one informal way to
crowdsource a context archive for a trusted data view, with readers proposing
corrections and a reviewer approving them, on top of two light-weight
pieces: a `data-dict.yaml` dictionary in the repository and the commons
package, set up in a single R file. It is a good fit when you have a
trusted view, a small reviewing audience, and no context platform to lean
on. Other [posit::conf(2026)](https://conf.posit.co/) talks cover that larger
problem, including more complex context management and managing data agents
at scale.

A model writes a weekly funnel report for
<img src="images/chickencloud-logo-inline.png" alt="ChickenCloud" height="32" align="absmiddle">,
a fictitious B2B SaaS company, and Posit Connect emails it. Readers reply through two Shiny apps:
a feedback app that turns a reviewer's correction into a standing directive the
next report must follow, and a chat app that answers questions about the report
from the same data, with the same rules, in a sandboxed R session.

<p align="center">
  <img src="images/weekly-email.png" alt="The top of the weekly email: the ChickenCloud masthead, four counts for the reporting period, links to the chat and feedback apps, and the first headline with its chart and evidence table." width="560">
</p>

<p align="center"><sub>The top of one weekly email, as it lands in the inbox and
as Connect renders it: the same HTML.</sub></p>

## Start here: did the newest cohort get worse?

A cohort is every lead that entered the funnel in one month. Read straight off
the June 30 snapshot, conversion falls from February to May, which looks like a
sales problem. Give every cohort the same 30 days to win, and May lands in the
middle of the pack. That trap is the reason this project exists.

After `renv::restore()` (R 4.5), run `Rscript examples/compare_cohorts.R` or
step through it. It builds the data in memory and needs no model and no
credentials.

```r
source("prep/build_cohort.R")
source("R/recipes.R")

leads <- generate_funnel_raw()
cohorts <- build_funnel_cohort(leads)
snapshot <- funnel_snapshot(cohorts)

# What share of each cohort had won by the date of the email?
by_email_date <- cohort_conversion(snapshot)
print(tail(by_email_date, 4))

# What share won within its first 30 days?
first_30_days <- cohort_conversion(snapshot, within_days = 30)
print(tail(first_30_days, 4))
```

`won` and `leads` are the numerator and denominator, and
`share_of_group_observed` says how much of each cohort had the full 30 days.
Neither table says how a cohort will eventually perform. The rest of this
README is about getting a model to make the second comparison, not the first,
every week. [Open the example](examples/compare_cohorts.R) ·
[Read the recipe](R/recipes.R)

## The loop

```
                          seeded generator
                                │
                     data/funnel_cohort.csv ──► funnel_snapshot()  (no hindsight)
                                                       │
                                     ┌─────────────────┴──────────────────┐
                                     │  pins on Connect (one board)       │
                                     │  funnel-snapshot   the data        │
                                     │  weekly-headlines  what was said   │
                                     │  demo-guidance     what was approved
                                     └───┬────────────────┬───────────┬───┘
                                         │                │           │
      weekly-report.Rmd ◄────────────────┘   apps/feedback│  apps/chat│
      ellmer + MCP Console, scheduled         corrections ─┘  questions┘
      ─► email via rsc_email_body_html        ─► directives    ─► commons agent:
      ─► weekly-headlines                                        recipes, R, plots

      data-dict.yaml: what every column means, read by both the report and the chat
```

**The report** (`weekly-report.Rmd`) gives a model a sandboxed R session
([MCP Console](https://github.com/posit-dev/mcp-console)) over a frozen
snapshot of the funnel, the house recipes for the calculations the business
relies on, the data dictionary, the approved directives, and the headlines of
earlier runs.
It asks for candidate questions, three developed headlines, and a submitted
report. On success the email goes out and the headlines are pinned. On
failure nothing is sent and the page shows the whole conversation.

**The feedback app** (`apps/feedback/app.R`) opens on the latest headlines. A
reader writes a correction about one of them; it is saved as pending feedback.
A collaborator on the app then approves it as a directive, as written or
edited. On Connect the approval tab is shown only to the app's owner and
collaborators and approving is refused for anyone else; locally there is no
login and anyone can approve. From the next run on, every report and chat is
given the directive.

**The chat app** (`apps/chat/app.R`) allows a user to ask questions about the
results in the report, or ask the agent to investigate something else. It is a
[commons](https://posit-dev.github.io/commons/) agent over the same
accumulated state, not a second AI system: the same snapshot and
`data-dict.yaml`, the house recipes as its trusted measures, and the
directives and headlines as its instructions. Each session gets its own
conversation and sandboxed R session; charts appear inline, and each answer is
marked as trusted (a recipe or the governed 30-day definition) or as the
model's own code.

## The Posit tools, and why each is here

| Tool | What it does here | Why this one |
|---|---|---|
| [ellmer](https://ellmer.tidyverse.org/) | Calls the model from R: the report's conversation, its tools (`submit_candidates`, `submit_headline`, `submit_report`), token counts for the budget. | The whole pipeline is R, and ellmer speaks to any major provider through one interface, so switching models is a setting (`INBOX_CHAT_PROVIDER`) rather than a rewrite. Tool calling is first-class, which is how the report hands in structured headlines instead of free text. |
| [MCP Console](https://github.com/posit-dev/mcp-console) | Gives the report's model a persistent, sandboxed R session over the snapshot, through the `mcp.console` R package. | An unattended model needs to explore data the way an analyst does, keeping state between steps, without being able to touch anything else. MCP Console enforces that at the operating-system level, not by asking the model nicely. |
| [commons](https://posit-dev.github.io/commons/) | Builds the chat agent from the snapshot, the dictionary, the recipes as measures, and the approved directives. | It is designed for exactly this: trusted calculations first, the model's own code only when none fits, and provenance on the answer. It also brings the chat's sandboxed R session, plots and Shiny UI. See Simon Couch and Sara Altman's posit::conf(2026) keynote, [Correct, reproducible, and transparent data agents](https://www.youtube.com/watch?v=QhWhz2V1jaw). |
| [data-dict.yaml](https://data-dict.tidyverse.org/) | The format of `data-dict.yaml`, and the CLI that validates it against the data. | One plain-text file that people and agents can both read and review, which commons consumes directly and the report renders into its prompt. |
| [Posit Connect](https://posit.co/products/enterprise/connect/) | Runs the report on a schedule and emails it, hosts both apps, holds the shared pins board, and controls who can approve. | The report, the apps and their shared state have to live somewhere that runs unattended, sends email, and knows who a reader is. Connect does all of that for R content, so the project needs no other infrastructure. |
| [pins](https://pins.rstudio.com/) | The shared state: the snapshot, the headlines of past runs, and the guidance (feedback and approved directives). | Versioned, readable from R anywhere, and backed by Connect in production or a local folder in development, with the same code. |
| [Shiny](https://shiny.posit.co/) and [shinychat](https://posit-dev.github.io/shinychat/) | The feedback app and the chat app. | Readers reply where they read: from links in the email to small apps on the same server, written in the same language as the report. |
| [R Markdown](https://rmarkdown.rstudio.com/) | The report runner, `weekly-report.Rmd`. | Connect schedules and emails rendered R Markdown natively, including a custom email body and attachments. |
| [renv](https://rstudio.github.io/renv/) and [rsconnect](https://rstudio.github.io/rsconnect/) | Pin the package versions; publish the three pieces to Connect. | A clean clone restores exactly the versions this was built with, and Connect rebuilds the same environment from them. |

## Repository layout

```
weekly-report.Rmd            the scheduled report: prompt, tools, budget, email
weekly-report.template.html  a doctype and the body: the Connect page is the email
deploy.R                     publishes all three to Connect, pins the snapshot
examples/compare_cohorts.R   the entry point: the cohort trap in a dozen lines
data-dict.yaml               the snapshot's columns, governed definitions, glossary

apps/chat/app.R              the chat app
apps/feedback/app.R          the feedback and directive-approval app

R/config.R                   paths, the board factory, provider, app URLs
R/snapshot.R                 the snapshot contract: cutoff stamped and verified
R/recipes.R                  the house recipes for conversion, timing, funnel, reach
R/report_contract.R          report envelope, validators, headline metrics
R/live_report.R              a model's report: evidence tables, limits, formatting
R/live_session.R             the runner's console, the dictionary prompt, context
R/commons_agent.R            the chat's commons agent: measures and instructions
R/headline_history.R         the weekly-headlines pin and the prompt built from it
R/snapshot_pin.R             the funnel-snapshot pin
R/feedback.R                 guidance state: feedback, directives, approvals
R/context_archive.R          what the model may know: definitions and directives
R/connect_access.R           who counts as a collaborator on Connect
R/token_budget.R             caps and the wrap-up notice for an unattended run
R/email_preview.R            the one email layout, page and mail alike
R/theme.R                    palette, stylesheet, inline styles, Shiny theme
R/charts.R                   evidence charts for the authored report kinds

prep/generate_data.R         the seeded generator -> data/funnel_raw.csv
prep/build_cohort.R          raw -> data/funnel_cohort.csv, and funnel_snapshot()
prep/build_initial_report.R  the first-run report the guidance state starts from

images/chickencloud-logo.png the logo, embedded in the email and the apps
config.example.R             the settings, with working defaults
renv.lock, renv/, .Rprofile  the pinned R packages
```

`data/`, `board/`, `artifacts/` and `bin/` are generated and ignored. The talk
material this was built alongside is not part of this repository.

## Running it locally

R 4.5 and `renv::restore()`. Then, in `~/.Renviron`:

```
ANTHROPIC_API_KEY=...      # the report and the chat call Anthropic through ellmer
CONNECT_SERVER=https://... # your Connect server; also builds the app links in the email
CONNECT_API_KEY=...        # a key for the publishing account
```

Build the data, once:

```sh
Rscript prep/generate_data.R
Rscript prep/build_cohort.R
```

For a local report run, install [MCP Console](https://github.com/posit-dev/mcp-console) (`uv tool install mcp-console`;
see [its install guide](https://github.com/posit-dev/mcp-console/blob/main/docs/CLIENTS.md)).
The chat needs no extra binary: commons runs its own sandboxed R session. To
check the dictionary, `uvx --from data-dict-yaml data-dict validate-spec data-dict.yaml`.
Locally the board is a versioned folder at `board/`; set `INBOX_BOARD` to use
another folder, or `INBOX_BOARD=connect` to use the Connect board from your
laptop.

```r
rmarkdown::render("weekly-report.Rmd")   # one live run; calls the model
shiny::runApp("apps/feedback")
shiny::runApp("apps/chat")
```

## Deploying to Posit Connect

```sh
Rscript deploy.R              # report, chat, feedback, then pins the snapshot
Rscript deploy.R report       # or: chat, feedback
```

The script fetches the Linux MCP Console release into `bin/mcp-console/`, bundles each piece
with the code it sources, registers your server with rsconnect, copies
`ANTHROPIC_API_KEY` into the report's and the chat's environment, and finally
pins the snapshot so the apps have data before the report has run. On Connect
nothing is configured: the server supplies `RSTUDIO_PRODUCT`, `CONNECT_SERVER`
and `CONNECT_API_KEY`, so all three pieces find the same board and the email
knows where the apps live.

Then, on Connect: run the report once and set its schedule and recipients; open
the feedback app and initialize the guidance state from the first-run report
(that approves nothing); open the chat.

The MCP Console release is pinned in `deploy.R` (v0.4.0) so that the binary
and the `mcp.console` package in `renv.lock` speak the same protocol; if you
change the pin, delete `bin/mcp-console` so the next deploy fetches the new
build, and watch the first run's log. Whether a release's Linux sandbox runs
inside your Connect container depends on the container: check the first run's
log, and see MCP Console's Linux compatibility notes if it fails.

## What keeps the report useful

The report and the chat are only as good as the context they are given. Most of
that context lives in two places: a data dictionary both agents read, and
[commons](https://posit-dev.github.io/commons/), which turns the dictionary and the house recipes into calculations
the chat can trust and show its work for.

- **A data dictionary the data cannot disagree with.** `data-dict.yaml`
  describes the frozen snapshot in the
  [data-dict.yaml](https://data-dict.tidyverse.org/) format: what a row is,
  what every column means and when it is filled in, its allowed values and
  ranges, and a glossary that names each trap in this data (outcome delay,
  late-populated attributes, multi-campaign touches, backfilled dates,
  hindsight). It is a contract, not just documentation: the data-dict CLI
  checks the file against the format
  (`uvx --from data-dict-yaml data-dict validate-spec data-dict.yaml`) and,
  given the snapshot as Parquet, checks the data against the file. The
  report runner renders it into its prompt and the chat hands it to commons,
  so both agents are told the same things about the same columns, in one file
  a person can review.
- **The equal-window rule as a governed definition.** The dictionary also
  defines `observed_30_days`, `won_within_30_days`, `conversion_30_day` and its
  denominator as expressions in data-dict's SQL-like language. commons
  validates and compiles them to DuckDB SQL, so "30-day conversion by cohort"
  is one trusted metric call rather than something the model rebuilds by hand,
  and it gives the same numbers as the house recipe for every complete cohort.
- **The house recipes as trusted measures.** `R/recipes.R` holds the
  calculations the business relies on: conversion, durations, the stage
  funnel and campaign reach. In the chat, commons offers each one as a measure
  the agent searches for and calls before writing code of its own; the measure
  only lets the model group by entry-assigned columns, which the recipes
  require. In the report, the same file is copied into the sandbox and the
  model is told to use it. Either way the code a reader is handed must be plain
  dplyr against the pinned snapshot, because that is all a reader has.
- **Answers that say where they came from.** commons follows a trusted path
  when one fits (a measure or a governed metric) and falls back to SQL or R it
  writes itself, in a sandboxed R session, when none does. Answers that use the
  data are marked as trusted or as the model's own code, so a reader knows how
  much to lean on a number.
- **Directives, not prose.** `context_archive()` is the one place that decides
  what the model may know: the initial definitions and the approved directives
  from the feedback app, each with who approved it and when, its id a hash of
  its text so a directive edited afterwards is refused. Feedback must be
  approved by a collaborator on the feedback app before it reaches either
  agent: the report's prompt, or the chat's commons instructions, which are
  rebuilt for every new chat session.
- **A sandbox that cannot see past the snapshot.** The report's R session runs
  in MCP Console with only the snapshot and the recipes in its workspace. It
  cannot read the rest of the project (the full cohort with its hindsight
  column, the boards with pending feedback, the generator), the pins caches,
  `~/.Renviron` or rsconnect's stored keys, and it starts with none of the
  process's API keys.
- **Memory of what was said.** Each run appends its headlines to the
  `weekly-headlines` pin and reads the last four runs back, with instructions
  not to repeat them and to say so when building on one.
- **A budget and a record.** Input, output and tool-call caps end a runaway run;
  past a threshold the next tool result asks the model to wrap up. Every tool
  call is logged to the Connect job log, and a run that ends without a report
  prints the entire conversation on its page.

## Configuration

| Variable | Default | What it does |
|---|---|---|
| `INBOX_BOARD` | `board` locally, `connect` on Connect | folder path, or `connect` for the Connect board |
| `INBOX_CHAT_PROVIDER`, `INBOX_CHAT_MODEL` | `anthropic`, `claude-sonnet-5` | any provider ellmer knows; the key goes in `~/.Renviron` |
| `INBOX_CONSOLE_SANDBOX` | `workspace` | MCP Console's sandbox profile for the report (`read_only` leaves the model unable to save its evidence) |
| `CONNECT_SERVER`, `CONNECT_API_KEY` | set by Connect for its content | the board, and the app links in the email |
| `ANTHROPIC_API_KEY` | | copied to the report and the chat by `deploy.R`; easily swapped for another provider's key, or for Ollama locally |

## License

See `LICENSE`.
