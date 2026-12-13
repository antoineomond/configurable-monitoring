# Live ggplot of a growing CSV file, served in the browser with Shiny.
#
# Run (on the server where the CSV is written):
#   CSV_FILE=/remote/path/app.log Rscript -e 'shiny::runApp("app.R", host="0.0.0.0", port=8080)'
# Then open http://<server>:8080
#
# Environment variables:
#   CSV_FILE     path of the CSV to watch                    (required)
#   CSV_SEP      field separator                              (default: ",")
#   POLL_MS      how often to check the file for changes, ms  (default: 1000)
#   MAX_ROWS     rows kept in memory and plotted, newest last (default: 5000)
#
# The file is read incrementally: each check reads only the bytes appended
# since the previous one, and one shared reader serves every open browser tab.

library(shiny)
library(ggplot2)

# Render plots with R's built-in png() device instead of the Cairo package,
# which breaks when it was compiled against an older system library (e.g. ICU).
options(shiny.usecairo = FALSE)

csv_file   <- Sys.getenv("CSV_FILE")
# The CSV has no header line: column names are fixed here.
col_names <- c("temperature", "humidity", "pressure", "gas", "rosc_freq_hz",
               "sequence_number", "tx_failures",
               "boot_count", "reset_reason",
               "sample", "len", "rssi", "snr")
default_x <- "sample"
default_y <- "temperature"
csv_sep    <- Sys.getenv("CSV_SEP", ",")
poll_ms    <- as.integer(Sys.getenv("POLL_MS", "1000"))
max_rows   <- as.integer(Sys.getenv("MAX_ROWS", "5000"))

if (csv_file == "") stop("Set CSV_FILE to the path of the CSV to watch")

# On startup, only the last few MiB of a big file are read (enough for
# MAX_ROWS lines of normal length), instead of the whole history.
init_bytes <- max(1024^2, max_rows * 512)

# ---- Incremental reader (shared by all sessions) ---------------------------

state <- new.env()
reset_state <- function() {
  state$offset <- 0             # bytes of the file already consumed
  state$lines  <- character(0)  # last max_rows data lines, raw text
}
reset_state()

read_bytes <- function(from, to) {
  con <- file(csv_file, "rb")
  on.exit(close(con))
  seek(con, from)
  readBin(con, "raw", n = to - from)
}

# Read complete lines in [from, to). Returns the lines and the offset just
# after the last newline, so a half-written final line is left for next time.
read_complete_lines <- function(from, to) {
  if (to <= from) return(list(lines = character(0), offset = from))
  bytes <- read_bytes(from, to)
  nl <- which(bytes == as.raw(10L))
  if (length(nl) == 0) return(list(lines = character(0), offset = from))
  last  <- nl[length(nl)]
  text  <- rawToChar(bytes[seq_len(last)])
  lines <- sub("\r$", "", strsplit(text, "\n", fixed = TRUE)[[1]])
  list(lines = lines, offset = from + last)
}

update_state <- function() {
  size <- file.size(csv_file)
  if (is.na(size)) { reset_state(); return() }        # file missing
  if (size < state$offset) reset_state()              # truncated / rotated

  # Big file at startup: jump close to the end, drop the partial first line.
  if (state$offset == 0 && size > init_bytes) {
    r <- read_complete_lines(size - init_bytes, size)
    r$lines <- r$lines[-1]
  } else {
    r <- read_complete_lines(state$offset, size)
  }
  state$offset <- r$offset

  # Keep only well-formed lines (right number of fields), so one garbled
  # line from the radio link can't break the whole plot.
  new <- r$lines[n_fields(r$lines) == length(col_names)]
  if (length(new)) state$lines <- tail(c(state$lines, new), max_rows)
}

n_fields <- function(lines) {
  lengths(regmatches(lines, gregexpr(csv_sep, lines, fixed = TRUE))) + 1L
}

parse_lines <- function() {
  if (length(state$lines) == 0) return(data.frame())
  tryCatch(
    read.csv(text = state$lines, header = FALSE, col.names = col_names,
             sep = csv_sep, stringsAsFactors = FALSE, strip.white = TRUE),
    error = function(e) data.frame()
  )
}

# One poller for the whole app: checks size + mtime every poll_ms, and only
# when they change reads the new bytes and re-parses the (capped) buffer.
shared_data <- reactivePoll(
  poll_ms, NULL,
  checkFunc = function() {
    info <- file.info(csv_file)
    paste(info$size, as.numeric(info$mtime))
  },
  valueFunc = function() {
    update_state()
    parse_lines()
  }
)

ui <- fluidPage(
  titlePanel(paste("Live data:", basename(csv_file))),
  sidebarLayout(
    sidebarPanel(
      width = 3,
      selectInput("x", "X axis", choices = NULL),
      selectInput("y", "Y series", choices = NULL, multiple = TRUE),
      radioButtons("geom", "Style", c("Line + points" = "both",
                                      "Line" = "line", "Points" = "point")),
      numericInput("last_n", "Show last N rows (0 = all)", 0, min = 0),
      hr(),
      textOutput("status")
    ),
    mainPanel(width = 9, plotOutput("plot", height = "600px"))
  )
)

server <- function(input, output, session) {
  data <- shared_data

  # Fill the column pickers when the set of columns changes.
  observeEvent(names(data()), {
    df   <- data()
    cols <- names(df)
    num  <- cols[vapply(df, is.numeric, logical(1))]
    sel_x <- if (isTruthy(input$x) && input$x %in% cols) input$x
             else if (default_x %in% cols) default_x else cols[1]
    sel_y <- intersect(input$y, num)
    if (length(sel_y) == 0)
      sel_y <- if (default_y %in% num) default_y else setdiff(num, sel_x)[1]
    updateSelectInput(session, "x", choices = cols, selected = sel_x)
    updateSelectInput(session, "y", choices = num, selected = sel_y)
  }, ignoreNULL = FALSE)

  output$status <- renderText({
    df <- data()
    sprintf("%d rows in memory (max %d) · updated %s",
            nrow(df), max_rows, format(Sys.time(), "%H:%M:%S"))
  })

  output$plot <- renderPlot({
    df <- data()
    req(nrow(df) > 0, input$x %in% names(df), length(input$y) > 0,
        all(input$y %in% names(df)))
    if (isTRUE(input$last_n > 0)) df <- tail(df, input$last_n)

    # Long format so each Y column becomes a coloured series.
    long <- do.call(rbind, lapply(input$y, function(col) {
      data.frame(x = df[[input$x]], value = df[[col]], series = col)
    }))
    long <- long[!is.na(long$value), ]

    p <- ggplot(long, aes(x = x, y = value, colour = series)) +
      labs(x = input$x, y = NULL, colour = NULL) +
      theme_minimal(base_size = 14) +
      theme(legend.position = "top")
    if (input$geom %in% c("both", "line"))  p <- p + geom_line()
    if (input$geom %in% c("both", "point")) p <- p + geom_point(size = 1.5)
    p
  })
}

shinyApp(ui, server)
