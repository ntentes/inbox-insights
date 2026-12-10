# Inbox Insights with ellmer and Posit Connect

The proof of concept behind the [posit::conf(2026)](https://conf.posit.co/) talk of the same name.

**Talk Abstract:** A demonstration of how to build a reliable workflow for automated metric 
reporting using AI agents when you don't have access to a formal context management system. 
The talk details a system designed to prevent AI analysis errors by providing the agent 
with a context archive, including data dictionaries, business logic through prewritten 
'house recipe' functions, and the mcp-repl package for safe, unsupervised code execution. Included 
is a walkthrough of the complete lifecycle: generating an automated report via R Markdown, 
utilizing a feedback app to correct AI interpretations of data, and providing stakeholders 
with a Shiny-based chat application for deeper investigation. The entire workflow is 
orchestrated and scheduled using Posit Connect to ensure consistent delivery of business-critical 
insights.

**When this fits:** There are many ways to give an agent context, and many
tools now ship with formal context management built in. This project is not
that. It shows one informal way to crowdsource a context archive for a trusted
data view. It is a good fit when you have a trusted view, a small reviewing audience, 
and no formal context layerto lean on. Other [posit::conf(2026)](https://conf.posit.co/) 
talks cover that larger problem, including more complex context management and managing data 
agents at scale.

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

## Changes since the talk

The abstract above describes the project as presented. Two things have moved
on since:

- **mcp-repl is now [mcp-console](https://github.com/posit-dev/mcp-console).**
  The project was renamed, and its R package, `mcp.console`, now adds it to an
  ellmer chat directly. The report runner uses `mcp.console::console_tools()`
  in place of mcptools and a hand-written `mcp-repl.json`, with the whole
  console configuration set in code: R only, the `workspace` sandbox profile
  (renamed from `workspace-write`; `INBOX_REPL_SANDBOX` is now
  `INBOX_CONSOLE_SANDBOX`), and no package downloads. The Linux
  release now ships sandbox helpers beside the binary, so `deploy.R` bundles
  `bin/mcp-console/` rather than a single file, and only with the report.
- **The chat and the data context are built on
  [commons](https://posit-dev.github.io/commons/) and
  [data-dict.yaml](https://data-dict.tidyverse.org/).** `data-dict.yaml`
  describes the snapshot the model sees: every column, the data's traps as a
  glossary, and the approved 30-day rule as governed definitions
  (`conversion_30_day` and its denominator). The chat is now a commons agent
  over that snapshot and dictionary, with the house recipes as trusted
  measures and the approved directives and latest headlines as its
  instructions. commons supplies the sandboxed R session, inline plots, and a
  marker on every answer saying whether it came from trusted code or from code
  the model wrote, so `R/chat_plots.R` is gone. The report runner reads the
  same dictionary into its prompt, so both are still told the same things.

The context archive, the feedback and approval flow, and the email are
unchanged. These changes need ellmer 0.5, shinychat 0.5 and S7 1.0, which
`renv.lock` now pins.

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
      ellmer + mcp-console, scheduled         corrections ─┘  questions┘
      ─► email via rsc_email_body_html        ─► directives    ─► commons agent:
      ─► weekly-headlines                                        recipes, R, plots

      data-dict.yaml: what every column means, read by both the report and the chat
```

**The report** (`weekly-report.Rmd`) gives a model a sandboxed R session
([mcp-console](https://github.com/posit-dev/mcp-console)) over a frozen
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

## Repository layout

```
weekly-report.Rmd            the scheduled report: prompt, tools, budget, email
weekly-report.template.html  a doctype and the body: the Connect page is the email
deploy.R                     publishes all three to Connect, pins the snapshot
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

For a local report run, install `mcp-console` (`uv tool install mcp-console`;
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

The script fetches the Linux `mcp-console` release into `bin/mcp-console/`, bundles each piece
with the code it sources, registers your server with rsconnect, copies
`ANTHROPIC_API_KEY` into the report's and the chat's environment, and finally
pins the snapshot so the apps have data before the report has run. On Connect
nothing is configured: the server supplies `RSTUDIO_PRODUCT`, `CONNECT_SERVER`
and `CONNECT_API_KEY`, so all three pieces find the same board and the email
knows where the apps live.

Then, on Connect: run the report once and set its schedule and recipients; open
the feedback app and initialize the guidance state from the first-run report
(that approves nothing); open the chat.

The `mcp-console` release is pinned in `deploy.R` (v0.4.0) so that the binary
and the `mcp.console` package in `renv.lock` speak the same protocol; if you
change the pin, delete `bin/mcp-console` so the next deploy fetches the new
build, and watch the first run's log. Whether a release's Linux sandbox runs
inside your Connect container depends on the container: check the first run's
log, and see mcp-console's Linux compatibility notes if it fails.

## What keeps the report useful

- **The house recipes.** `R/recipes.R` is copied into the sandbox and the model
  is told to use it for conversion, durations, the funnel and campaign reach, so
  its numbers are computed the way the business computes them. The chat gets
  the same recipes as commons measures. The code it
  hands in must still be plain dplyr against the pinned snapshot, because that
  is all a reader has.
- **A dictionary the data cannot disagree with.** `data-dict.yaml` describes
  the snapshot in the [data-dict.yaml](https://data-dict.tidyverse.org/)
  format, validates against the data, and names each trap (outcome delay,
  late-populated attributes, touches, backfilled dates) where the model reads
  about the column. The approved 30-day rule is in it as a governed
  definition, which commons compiles to SQL and the tests check against the
  recipe.
- **Directives, not prose.** `context_archive()` is the one place that decides
  what the model may know: the initial definitions and the approved directives
  from the feedback app, each with who approved it and when, its id a hash of
  its text so a directive edited afterwards is refused. Feedback must be
  approved by a collaborator on the feedback app before it reaches the next
  prompt.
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
| `INBOX_CONSOLE_SANDBOX` | `workspace` | mcp-console's sandbox profile for the report (`read_only` leaves the model unable to save its evidence) |
| `CONNECT_SERVER`, `CONNECT_API_KEY` | set by Connect for its content | the board, and the app links in the email |
| `ANTHROPIC_API_KEY` | | copied to the report and the chat by `deploy.R`; easily swapped for another provider's key, or for Ollama locally |

## License

See `LICENSE`.
