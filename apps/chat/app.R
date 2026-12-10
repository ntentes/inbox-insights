# A thin interface over what the report already accumulated, not a second AI
# system. The chat is a commons agent (R/commons_agent.R) over the same frozen
# snapshot, the same data-dict.yaml and the same approved context as the report
# runner, with the house recipes as its trusted measures and the latest
# headlines from the shared board. It opens already knowing what the reader is
# looking at.
#
# commons brings the sandboxed R session, plots, and a marker on each answer
# saying whether trusted code or the model's own code produced it.
#
# Locally this file is apps/chat/app.R; deploy.R stages it at the root of the
# Connect bundle next to the R/ and prep/ files it sources.
here::i_am(if (file.exists("config.example.R")) "app.R" else "apps/chat/app.R")

library(shiny)
library(bslib)
library(shinychat)

source(here::here("R", "snapshot_pin.R"))
source(here::here("R", "commons_agent.R"))
source(here::here("R", "theme.R"))

board <- inbox_board()
snapshot <- current_snapshot(board)
latest <- latest_headlines(read_headline_history(board))

# Built once: data, dictionary, measures and context are the same for every
# reader. Each session gets its own agent, and so its own conversation.
funnel_commons <- inbox_commons(snapshot, board, latest)

greeting <- function() {
  if (!nrow(latest)) {
    return(paste(
      "No live report has run against this board yet. Ask me anything about the",
      "funnel snapshot."
    ))
  }
  bullets <- sprintf("%d. **%s** %s", latest$slot, latest$title, latest$finding)
  paste0(
    "I have the weekly report generated ", substr(latest$generated_at[[1]], 1, 10),
    " (data as of ", latest$data_as_of[[1]], ") in front of me. Its headlines:\n\n",
    paste(bullets, collapse = "\n"),
    "\n\nAsk me to check one, cut it differently, or look at something it missed.",
    " I work from the same frozen snapshot the report used, and nothing here has",
    " been reviewed."
  )
}

headline_summary <- function(row) {
  div(class = "accent-rule mb-3",
    div(class = "small text-muted-warm", sprintf("Headline %d", row$slot)),
    div(class = "fw-semibold", row$title),
    div(class = "small", row$finding)
  )
}

ui <- page_sidebar(
  title = inbox_app_masthead(paste(INBOX_COMPANY, "Weekly Insights: Chat")),
  window_title = paste(INBOX_COMPANY, "Weekly Insights: Chat"),
  theme = inbox_bs_theme(commons::commons_theme()),
  fillable = TRUE,
  sidebar = sidebar(width = 360, open = "desktop", title = "The loaded report",
    if (nrow(latest)) {
      tagList(
        p(class = "small text-muted-warm",
          sprintf("Generated %s, data as of %s.", substr(latest$generated_at[[1]], 1, 10), latest$data_as_of[[1]])),
        lapply(seq_len(nrow(latest)), function(i) headline_summary(latest[i, ]))
      )
    } else {
      p(class = "small text-muted-warm", "No live report has run yet.")
    },
    hr(),
    p(class = "small text-muted-warm",
      "Answers marked as trusted come from the house recipes or the approved",
      "30-day definition. Anything else is code the model wrote, in a sandboxed",
      "R session over the same snapshot the report used.")
  ),
  div(class = "small text-muted-warm mb-2",
    "A model wrote the report and writes the answers here; neither has been reviewed.",
    "Check a number before acting on it."),
  chat_ui("chat", greeting = greeting(), width = "100%", fill = TRUE,
    drawer = chat_drawer(width = 640, open = FALSE))
)

server <- function(input, output, session) {
  provider <- inbox_provider()
  agent <- commons::agent(
    ellmer::chat(paste0(provider$provider, "/", provider$model), echo = "none"),
    commons = funnel_commons
  )
  commons::commons_server("chat", agent)
}

shinyApp(ui, server)
