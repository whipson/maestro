#' Class for an individual maestro pipeline
#' A pipeline is defined as a single R script with a schedule or input
#' @keywords internal
MaestroPipeline <- R6::R6Class(
  "MaestroPipeline",

  public = list(
    #' @description
    #' Create a new Pipeline object
    #' @param script_path path to the script
    #' @param pipe_name name of the pipeline
    #' @param frequency frequency of the pipeline (e.g., 1 day)
    #' @param start_time_raw start time as a raw string from the @maestroStartTime tag
    #' @param tz time zone of the pipeline
    #' @param hours specific hours of the day
    #' @param days specific days of week or month
    #' @param months specific months of year
    #' @param skip whether to skip the pipeline regardless of scheduling
    #' @param log_level log level of the pipeline
    #' @param inputs names of pipelines that this pipeline is dependent on for input
    #' @param outputs names of pipelines for which this pipeline is a dependency
    #' @param priority priority of the pipeline
    #' @param flags arbitrary pipelines flags
    #' @param run_if string representing an R expression that can be evaluated and returns TRUE or FALSE; or NULL
    #' @param is_collect logical; TRUE when @maestroInputs uses collect() fan-in marker
    #' @param map named list of key=expr_string pairs from @maestroMap, or NULL
    #' @param labels list of key-value pairs for pipeline labeling
    #' @param cascade character vector of tag types to cascade to downstream pipelines
    #'
    #' @return MaestroPipeline object
    initialize = function(
      script_path,
      pipe_name,
      frequency = NA_character_,
      start_time_raw = NA_character_,
      tz = NA_character_,
      hours = NULL,
      days = NULL,
      months = NULL,
      skip = FALSE,
      log_level = "INFO",
      inputs = NULL,
      outputs = NULL,
      priority = Inf,
      flags = c(),
      run_if = NULL,
      is_collect = FALSE,
      map = NULL,
      labels = list(),
      cascade = character()
    ) {

      # Update the private attributes
      private$script_path <- script_path
      private$pipe_name <- pipe_name
      private$skip <- skip
      private$log_level <- log_level
      private$inputs <- inputs
      private$outputs <- outputs
      private$priority <- priority
      private$flags <- flags
      private$labels <- labels
      private$cascade <- cascade
      private$original_labels <- labels
      private$original_log_level <- log_level
      private$run_if <- if (!is.null(run_if) && trimws(run_if) == "") {
        NULL
      } else {
        run_if
      }
      private$is_collect <- is_collect
      private$map <- map

      if (is.null(inputs)) {
        private$tz <- tz
        private$frequency <- frequency
        private$start_time_raw <- start_time_raw

        private$hours <- hours
        private$months <- months

        # Create units and n
        withCallingHandlers(
          {
            nunits <- purrr::map(
              frequency,
              purrr::possibly(
                ~ {
                  parse_rounding_unit(.x)
                },
                otherwise = list(n = NA, unit = NA)
              )
            )
          },
          purrr_error_indexed = function(err) {
            rlang::cnd_signal(err$parent)
          }
        )

        # Create days_of_week and days_of_month from days
        days_of_week <- purrr::map_if(
          days,
          is.factor,
          as.numeric,
          .else = ~NA_real_
        ) |>
          purrr::discard(is.na) |>
          purrr::list_c()
        days_of_month <- purrr::map_if(
          days,
          is.numeric,
          ~.x,
          .else = ~NA_real_
        ) |>
          purrr::discard(is.na) |>
          purrr::list_c()

        # Update the transformed private attributes
        private$frequency_n <- purrr::map_int(nunits, "n")
        private$frequency_unit <- purrr::map_chr(nunits, "unit")
        private$days_of_week <- days_of_week %n% 1:7
        private$days_of_month <- days_of_month %n% 1:31
      }
    },

    #' @description
    #' Prints the pipeline
    print = function() {
      cli::cli_h3("Maestro Pipeline: {.emph {private$pipe_name}}")
      cli::cli_text("{.file {private$script_path}}")
      cli::cli_h3("Schedule")

      if (!is.null(private$inputs)) {
        cli::cli_li("Dependent on: {private$inputs}")
      } else {
        cli::cli_li("Frequency: {private$frequency}")
        cli::cli_li("Start Time: {private$start_time_raw}")
      }

      if (!is.null(private$hours)) {
        cli::cli_li("Hours: {private$hours}")
      }

      if (!is.null(private$days_of_week)) {
        cli::cli_li("Days of week: {private$days_of_week}")
      }

      if (!is.null(private$days_of_month)) {
        cli::cli_li("Days of month: {private$days_of_month}")
      }

      if (!is.null(private$months)) {
        cli::cli_li("Months: {private$months}")
      }

      cli::cli_h3("Status")
      switch(
        private$status,
        `Not Run` = cli::cli_li(cli::col_magenta(private$status)),
        `Success` = cli::cli_li(cli::col_green(private$status)),
        `Warning` = cli::cli_li(cli::col_yellow(private$status)),
        `Error` = cli::cli_li(cli::col_red(private$status)),
        cli::cli_li("Unknown")
      )

      if (!is.na(private$run_time_start)) {
        cli::cli_li("On: {private$run_time_start}")
      }
    },

    #' @description
    #' Runs the pipeline
    #' @param resources named list of arguments and values to pass to the pipeline
    #' @param log_file path to the log file for logging
    #' @param quiet whether to silence console output
    #' @param log_file_max_bytes maximum bytes of the log file before trimming
    #' @param .input input values from upstream pipelines
    #' @param depth number of inputting pipelines above the current
    #' @param log_to_console whether or not to output statements in the console (FALSE is to suppress and append to log)
    #' @param log_layout a `logger` layout function used to format log lines (default is the maestro layout)
    #' @param run_id unique id for the run
    #' @param input_run_id unique id of the run that inputted into the current run (NA if there is no input)
    #' @param lineage character vector of upstream pipeline names ordered from first to latest (or empty if no upstream pipes)
    #' @param iter iteration number for dynamic fanout
    #' @param pre_error trigger error from outside execution
    #' @param ... additional arguments (unused)
    #'
    #' @return invisible
    run = function(
      resources = list(),
      log_file = tempfile(),
      quiet = FALSE,
      log_file_max_bytes = 1e6,
      .input = NULL,
      depth = 0,
      log_to_console = FALSE,
      log_layout = maestro_logger,
      run_id = NA_character_,
      input_run_id = NA_character_,
      lineage = c(),
      iter = NULL,
      pre_error = NULL,
      ...
    ) {
      internal_run_id <- make_id()

      pipe_name <- private$pipe_name
      script_path <- private$script_path
      log_level <- private$log_level
      lineage <- paste0(c(lineage, pipe_name), collapse = "->")

      private$insert_run_time_attributes(
        internal_run_id,
        list(
          invoked = FALSE,
          success = NA,
          errors = 0L,
          warnings = 0L,
          messages = 0L
        )
      )

      if (!is.null(pre_error)) {
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            run_id = run_id,
            invoked = TRUE,
            input_run_id = input_run_id,
            lineage = lineage
          )
        )
        prepend <- if (depth == 0) {
          ""
        } else {
          marker <- if (private$is_collect) "|-+" else "|-"
          cli::format_inline(rep("  ", times = depth - 1), marker)
        }
        iter_label <- if (!is.null(iter)) cli::format_inline(cli::col_blue("[{iter}]")) else ""
        if (!quiet) {
          cli::cli_progress_step("{prepend}{cli::col_blue(pipe_name)}{iter_label}")
        }
        tryCatch(
          stop(pre_error),
          error = private$pre_error_handler(internal_run_id = internal_run_id)
        )
        if (!quiet) cli::cli_progress_done(result = "failed")
        return(invisible())
      }

      if (log_to_console) {
        logger_fun <- logger::appender_tee
      } else {
        logger_fun <- logger::appender_file
      }

      # Set the logger to null - we just want the text in a variable
      logger::log_threshold(level = log_level, namespace = pipe_name)
      logger::log_appender(
        appender = logger_fun(log_file, max_bytes = log_file_max_bytes),
        namespace = pipe_name
      )
      logger::log_layout(log_layout, namespace = pipe_name)

      # Create a context (environment) for running the pipeline
      if (is.null(private$sourced_context)) {
        maestro_context <- new.env()
        # Source the script
        withCallingHandlers(
          source(script_path, local = maestro_context),
          error = private$error_handler,
          warning = private$warning_handler,
          message = private$message_handler
        )
        private$sourced_context <- maestro_context
      } else {
        maestro_context <- private$sourced_context
      }

      resources <- append(resources, list(.input = .input))
      args <- formals(pipe_name, envir = maestro_context)

      prepend <- if (depth == 0) {
        ""
      } else {
        marker <- if (private$is_collect) "|-+" else "|-"
        cli::format_inline(rep("  ", times = depth - 1), marker)
      }

      iter_label <- if (!is.null(iter)) cli::format_inline(cli::col_blue("[{iter}]")) else ""

      do_run <- TRUE
      if (!is.null(private$run_if)) {
        if (!quiet) {
          cli::cli_progress_step("{prepend}{cli::col_blue(pipe_name)}{iter_label} (?)")
        }

        cond <- withCallingHandlers(
          eval_code_str(
            private$run_if,
            vars = resources,
            inherit = maestro_context
          ),
          error = private$cond_error_handler(internal_run_id = internal_run_id),
          warning = private$cond_warning_handler(
            internal_run_id = internal_run_id
          ),
          message = private$cond_message_handler(
            internal_run_id = internal_run_id
          )
        )

        if (!rlang::is_scalar_logical(cond)) {
          withCallingHandlers(
            stop(
              glue::glue("`{private$run_if}` did not return a single boolean."),
              call. = FALSE
            ),
            error = private$cond_error_handler(
              internal_run_id = internal_run_id
            )
          )
        }

        do_run <- cond
      }

      if (!do_run) {
        return(invisible())
      }

      private$status <- "Success"

      run_time_start <- private$now_report()
      private$run_time_start <- run_time_start

      if (!quiet) {
        cli::cli_progress_step("{prepend}{cli::col_blue(pipe_name)}{iter_label}")
      }

      private$insert_run_time_attributes(
        internal_run_id,
        list(
          run_id = run_id,
          invoked = TRUE,
          pipeline_started = run_time_start,
          input_run_id = input_run_id,
          lineage = lineage
        )
      )

      # Make this pipeline's identity available to update_metric() for the
      # duration of the pipeline body's execution, without requiring the user
      # to pass the pipe name themselves. Cleared unconditionally afterwards.
      maestro_pkgenv$run_context_pipe <- self
      maestro_pkgenv$run_context_run_id <- run_id
      on.exit(
        {
          maestro_pkgenv$run_context_pipe <- NULL
          maestro_pkgenv$run_context_run_id <- NULL
        },
        add = TRUE
      )

      results <- withCallingHandlers(
        {
          # Identify args with no default value (i.e. required args)
          required_args <- names(args)[sapply(args, function(x) identical(x, quote(expr = )))]
          missing_args <- setdiff(required_args, names(resources))
          if (length(missing_args) > 0) {
            stop(
              paste0(
                "missing argument",
                if (length(missing_args) > 1) "s" else "",
                " ",
                paste0("`", missing_args, "`", collapse = ", "),
                " - pass via `resources = list(",
                paste0(missing_args, " = ...", collapse = ", "),
                ")`"
              ),
              call. = FALSE
            )
          }
          do.call(
            pipe_name,
            args = resources[intersect(names(args), names(resources))],
            envir = maestro_context
          )
        },
        error = private$error_handler(internal_run_id = internal_run_id),
        warning = private$warning_handler(internal_run_id = internal_run_id),
        message = private$message_handler(internal_run_id = internal_run_id)
      )

      private$returns <- results

      run_time_end <- private$now_report()

      private$run_time_artifacts[[run_id]] <- results
      private$insert_run_time_attributes(
        internal_run_id,
        list(
          success = TRUE,
          pipeline_ended = run_time_end
        )
      )

      invisible()
    },

    #' @description
    #' Get the pipeline name
    #' @return pipeline_name
    get_pipe_name = function() {
      private$pipe_name
    },

    #' @description
    #' Get the frequency n and unit as a list
    #' @return list with n and unit
    get_frequency_nunits = function() {
      list(n = private$frequency_n, unit = private$frequency_unit)
    },

    #' @description
    #' Get the schedule as a data.frame
    #' @return data.frame
    get_schedule = function() {
      dplyr::tibble(
        script_path = private$script_path %n% NA_character_,
        pipe_name = private$pipe_name %n% NA_character_,
        frequency = private$frequency %n% NA_character_,
        start_time = if (!is.null(private$inputs)) {
          lubridate::NA_POSIXct_
        } else {
          private$resolve_start_time(lubridate::now())
        },
        tz = private$tz %n% NA_character_,
        skip = private$skip %n% NA,
        log_level = private$log_level %n% NA_character_,
        frequency_n = private$frequency_n %n% NA_integer_,
        frequency_unit = private$frequency_unit %n% NA_character_,
        priority = private$priority %n% NA_integer_
      )
    },

    #' @description
    #' Set the timezone in which run start/end times and next run are reported
    #' @param tz timezone string
    #' @return invisible
    set_report_tz = function(tz) {
      private$report_tz <- tz
      invisible()
    },

    #' @description
    #' Check whether a pipeline is scheduled to run based on orchestrator frequency and current time
    #' @param orch_unit unit of the orchestrator (e.g., day)
    #' @param orch_n number of units of the frequency
    #' @param check_datetime datetime against which to check the timeliness of the pipeline (should almost always be now)
    #' @param ... unused
    #' @return MaestroPipeline
    check_timeliness = function(
      orch_unit,
      orch_n,
      check_datetime = lubridate::now(),
      ...
    ) {
      # Report all timestamps in the timezone of the orchestrator's check_datetime
      private$report_tz <- lubridate::tz(check_datetime)

      if (private$skip) {
        return(FALSE)
      }
      if (!is.null(private$inputs)) {
        return(TRUE)
      } # pipes with a dependency are always timely

      orch_string <- paste(orch_n, orch_unit)
      check_datetime_round <- timechange::time_round(
        lubridate::with_tz(check_datetime, private$tz),
        unit = orch_string
      )

      start_time <- private$resolve_start_time(check_datetime)

      # One step in pipeline frequency as a difftime/duration
      .one_freq_step <- function() {
        unit <- private$frequency_unit
        n <- private$frequency_n
        switch(
          unit,
          second = lubridate::seconds(n),
          minute = lubridate::minutes(n),
          hour = lubridate::hours(n),
          day = lubridate::days(n),
          week = lubridate::weeks(n),
          month = months(n),
          year = lubridate::years(n)
        )
      }

      # Check if a datetime passes all sub-day/calendar filters
      .passes_filters <- function(dt) {
        if (!all(0:23 %in% private$hours) && !lubridate::hour(dt) %in% private$hours) return(FALSE)
        if (!all(1:7 %in% private$days_of_week) && !lubridate::wday(dt, week_start = 1) %in% private$days_of_week) return(FALSE)
        if (!all(1:31 %in% private$days_of_month) && !lubridate::mday(dt) %in% private$days_of_month) return(FALSE)
        if (!all(1:12 %in% private$months) && !lubridate::month(dt) %in% private$months) return(FALSE)
        TRUE
      }

      prev <- .prev_on_cycle(
        start_time,
        current = check_datetime,
        amount = private$frequency_n,
        unit = private$frequency_unit
      )

      if (is.na(prev)) {
        # Could be: (a) pipeline hasn't started yet, or (b) check_datetime is
        # exactly on a cycle point (epsilon in .prev_on_cycle pushes it to NA).\
        # Detect case (b) by nudging forward 1 second.
        prev_eps <- .prev_on_cycle(
          start_time,
          current = check_datetime + lubridate::seconds(1),
          amount = private$frequency_n,
          unit = private$frequency_unit
        )
        if (!is.na(prev_eps) && as.integer(prev_eps) == as.integer(check_datetime)) {
          # check_datetime is exactly on a cycle point — treat it as prev
          prev <- prev_eps
        } else {
          # Pipeline truly hasn't started yet
          private$next_run <- lubridate::with_tz(start_time, private$report_tz)
          return(FALSE)
        }
      }

      # .prev_on_cycle returns strictly before check_datetime.
      # The current cycle slot could be either prev (when the orch frequency is
      # finer than the pipeline frequency and prev rounds into the current slot)
      # or prev + one_step (when the pipeline runs exactly at check_datetime).
      # Check both candidates and use whichever matches.
      current_cycle <- lubridate::as_datetime(prev + .one_freq_step())

      prev_round <- timechange::time_round(prev, unit = orch_string)
      current_cycle_round <- timechange::time_round(current_cycle, unit = orch_string)

      as_comparable <- function(dt) as.integer(dt)
      check_int <- as_comparable(check_datetime_round)

      matched_slot <- if (as_comparable(prev_round) == check_int) {
        prev
      } else if (as_comparable(current_cycle_round) == check_int) {
        current_cycle
      } else {
        NULL
      }

      is_scheduled_now <- !is.null(matched_slot) && .passes_filters(matched_slot)

      next_seq_start <- if (!is.null(matched_slot) && identical(as.integer(matched_slot), as.integer(current_cycle))) {
        current_cycle + .one_freq_step()
      } else {
        current_cycle
      }

      next_seq <- get_pipeline_run_sequence(
        pipeline_n = private$frequency_n,
        pipeline_unit = private$frequency_unit,
        pipeline_datetime = next_seq_start,
        check_datetime = next_seq_start + lubridate::days(.run_sequence_min_days_out(private$frequency_unit)),
        pipeline_hours = private$hours,
        pipeline_days_of_week = private$days_of_week,
        pipeline_days_of_month = private$days_of_month,
        pipeline_months = private$months
      )

      private$next_run <- if (length(next_seq) > 0) {
        lubridate::with_tz(
          timechange::time_round(next_seq[[1]], unit = orch_string),
          private$report_tz
        )
      } else {
        NULL
      }

      return(is_scheduled_now)
    },

    #' @description
    #' Get status of the pipeline as a data.frame
    #' @return data.frame
    get_status = function() {
      dplyr::tibble(
        pipe_name = private$pipe_name,
        script_path = private$script_path,
        dplyr::mutate(
          private$run_time_attributes,
          dplyr::across(
            dplyr::any_of(c("pipeline_started", "pipeline_ended")),
            ~lubridate::with_tz(.x, private$report_tz)
          )
        ),
        next_run = private$next_run
      )
    },

    #' @description
    #' Get status of the pipeline as a string
    #' @return character
    get_status_chr = function() {
      private$status
    },

    #' @description
    #' Names of pipelines that receive input from this pipeline
    #' @return character
    get_outputs = function() {
      private$outputs
    },

    #' @description
    #' Names of pipelines that input into this pipeline
    #' @return character
    get_inputs = function() {
      private$inputs
    },

    #' @description
    #' Get priority of the pipeline
    #' @return numeric
    get_priority = function() {
      private$priority
    },

    #' @description
    #' Get immediate return values from the pipeline for downstream pipelines
    #' @return list
    get_returns = function() {
      private$returns
    },

    #' @description
    #' Get artifacts (return values) from the pipeline
    #' @return list
    get_artifacts = function() {
      if (length(private$run_time_artifacts) == 1) {
        return(private$run_time_artifacts[[1]])
      }
      private$run_time_artifacts
    },

    #' @description
    #' Get the number of completed artifact runs (iterations) for this pipeline
    #' @return integer
    get_n_artifacts = function() {
      length(private$run_time_artifacts)
    },

    #' @description
    #' Get the number of times this pipeline was invoked (successes + errors).
    #' For @maestroMap pipelines this equals the number of iterations that have
    #' finished, regardless of outcome.
    #' @return integer
    get_n_invocations = function() {
      sum(private$run_time_attributes$invoked, na.rm = TRUE)
    },

    #' @description
    #' Get all artifact values as a plain unnamed list, regardless of how many
    #' iterations have run. Used by collect() to gather each-pipe outputs.
    #' @return list
    get_all_returns = function() {
      unname(as.list(private$run_time_artifacts))
    },

    #' @description
    #' Record, overwrite, or increment a metric value for a given run of this
    #' pipeline. Intended to be called via the exported `update_metric()`
    #' function during pipeline execution, not called directly.
    #' @param name character scalar; the metric name
    #' @param value numeric scalar value to record for `name`
    #' @param run_id character; the run id to record the metric against
    #' @param increment logical; if `TRUE`, `value` is added to the existing
    #'   metric value (or set as-is if the metric doesn't exist yet) instead
    #'   of overwriting it. Default `FALSE`.
    #' @return invisible
    set_metric = function(name, value, run_id, increment = FALSE) {
      if (is.null(private$run_time_metrics[[run_id]])) {
        private$run_time_metrics[[run_id]] <- list()
      }
      if (increment && !is.null(private$run_time_metrics[[run_id]][[name]])) {
        value <- private$run_time_metrics[[run_id]][[name]] + value
      }
      private$run_time_metrics[[run_id]][[name]] <- value
      invisible()
    },

    #' @description
    #' Get metrics recorded for this pipeline (via `update_metric()`) as a long
    #' data.frame, one row per run/metric combination.
    #' @return data.frame
    get_metrics = function() {
      purrr::imap(private$run_time_metrics, ~{
        dplyr::tibble(
          run_id = .y,
          metric = names(.x),
          value = as.numeric(unlist(.x, use.names = FALSE))
        )
      }) |>
        purrr::list_rbind()
    },

    #' @description
    #' Get list of errors from the pipeline
    #' @return list
    get_errors = function() {
      private$errors
    },

    #' @description
    #' Get list of warnings from the pipeline
    #' @return list
    get_warnings = function() {
      private$warnings
    },

    #' @description
    #' Get list of messages from the pipeline
    #' @return list
    get_messages = function() {
      private$messages
    },

    #' @description
    #' Get the flags of a pipeline as a vector
    #' @return character
    get_flags = function() {
      private$flags
    },

    #' @description
    #' Get the labels of a pipeline as a data.frame
    #' @return data.frame
    get_labels = function() {
      purrr::map(private$labels, ~{
        dplyr::tibble(
          label = .x[[1]],
          value = .x[[2]]
        )
      }) |> 
        purrr::list_rbind()
    },

    #' @description
    #' Get whether the pipeline uses `collect` for fan in
    #' @return logical
    get_is_collect = function() {
      private$is_collect
    },

    #' @description
    #' Get the .input value to iterate over
    #' @return character
    get_map = function() {
      private$map
    },

    #' @description
    #' Get whether the pipeline uses an iterator for dynamic fan out
    #' @return logical
    get_is_map = function() {
      !is.null(private$map)
    },

    #' @description
    #' Get the number of iterations expected for this @maestroMap pipeline.
    #' Set by run_pipe() just before the scatter loop so that resolve_collect_input()
    #' can compare against get_n_invocations() without depending on the upstream
    #' return value's length (which is wrong when a field selector is used).
    #' @return integer or NULL
    get_n_expected_iterations = function() {
      private$n_expected_iterations
    },

    #' @description
    #' Record the number of iterations that will be dispatched for this @maestroMap pipeline.
    #' @param n integer
    #' @return invisible
    set_n_expected_iterations = function(n) {
      private$n_expected_iterations <- as.integer(n)
      invisible()
    },

    #' @description
    #' Update the inputs of a pipeline
    #' @param inputs character vector of inputting pipeline names
    #' @return vector
    update_inputs = function(inputs) {
      private$inputs <- inputs
    },

    #' @description
    #' Update the outputs of a pipeline
    #' @param outputs character vector of outputting pipeline names
    #' @return vector
    update_outputs = function(outputs) {
      private$outputs <- outputs
    },

    #' @description
    #' Get the cascade tag types for this pipeline
    #' @return character vector
    get_cascade = function() {
      private$cascade
    },

    #' @description
    #' Merge cascaded labels in; local keys always win.
    #' For keys not present in the pipeline's own (original) labels, adds or
    #' overwrites with the cascaded value — allowing a nearer ancestor to
    #' overwrite a farther one when processed in topological order.
    #' @param labels list of character vectors c(key, value) to cascade in
    #' @return invisible
    update_labels = function(labels) {
      original_keys <- purrr::map_chr(private$original_labels, ~.x[[1]])
      purrr::walk(labels, ~{
        key <- .x[[1]]
        if (!key %in% original_keys) {
          cur_keys <- purrr::map_chr(private$labels, ~.x[[1]])
          existing_idx <- which(cur_keys == key)
          if (length(existing_idx) > 0) {
            private$labels[[existing_idx[1]]] <- .x
          } else {
            private$labels <- c(private$labels, list(.x))
          }
        }
      })
      invisible()
    },

    #' @description
    #' Union-append cascaded flags; flags already present are not duplicated.
    #' @param flags character vector of flags to cascade in
    #' @return invisible
    update_flags = function(flags) {
      private$flags <- unique(c(private$flags, flags))
      invisible()
    },

    #' @description
    #' Cascade a log level; only applies when the pipeline's own log level is
    #' "INFO" (the default, treated as "not explicitly set").
    #' @param log_level character scalar log level to cascade
    #' @return invisible
    update_log_level = function(log_level) {
      if (private$original_log_level == "INFO") {
        private$log_level <- log_level
      }
      invisible()
    },

    #' @description
    #' Resets run time attributes
    #' @return invisible
    reset_run_time_attributes = function() {
      private$run_time_attributes <- dplyr::tibble(
        internal_run_id = NA_character_,
        invoked = FALSE,
        success = NA,
        pipeline_started = lubridate::NA_POSIXct_,
        pipeline_ended = lubridate::NA_POSIXct_,
        errors = 0L,
        warnings = 0L,
        messages = 0L,
        run_id = NA_character_,
        input_run_id = NA_character_,
        lineage = NA_character_
      )
      private$status <- "Not Run"
      private$errors <- NULL
      private$warnings <- NULL
      private$messages <- NULL
      private$returns <- NULL
      private$run_time_start <- lubridate::NA_POSIXct_
      private$n_expected_iterations <- NULL
    },

    #' @description
    #' Get the run sequence of a pipeline
    #' @param n optional sequence limit
    #' @param min_datetime optional minimum datetime
    #' @param max_datetime optional maximum datetime
    #' @return vector
    get_run_sequence = function(
      n = NULL,
      min_datetime = NULL,
      max_datetime = NULL
    ) {
      if (!is.null(private$inputs)) return(NULL)

      now <- lubridate::now()

      anchor <- if (!is.null(min_datetime)) {
        lubridate::as_datetime(min_datetime)
      } else {
        now
      }

      extend_to <- if (!is.null(max_datetime)) {
        lubridate::as_datetime(max_datetime)
      } else {
        now + lubridate::days(.run_sequence_days_out(private$frequency_unit))
      }

      resolved_start <- private$resolve_start_time(anchor)

      start_time_adj <- .prev_on_cycle(
        resolved_start,
        current = anchor,
        amount = private$frequency_n,
        unit = private$frequency_unit
      )
      if (is.na(start_time_adj)) start_time_adj <- resolved_start

      seq <- get_pipeline_run_sequence(
        pipeline_n = private$frequency_n,
        pipeline_unit = private$frequency_unit,
        pipeline_datetime = start_time_adj,
        check_datetime = extend_to,
        pipeline_hours = private$hours,
        pipeline_days_of_week = private$days_of_week,
        pipeline_days_of_month = private$days_of_month,
        pipeline_months = private$months
      )

      if (!is.null(n)) {
        seq <- seq[seq_len(min(length(seq), as.integer(n)))]
      }

      if (!is.null(min_datetime)) {
        min_datetime <- lubridate::as_datetime(min_datetime)
        seq <- seq[seq >= min_datetime]
      }

      if (!is.null(max_datetime)) {
        max_datetime <- lubridate::as_datetime(max_datetime)
        seq <- seq[seq <= max_datetime]
      }

      seq
    }
  ),

  private = list(
    script_path = NA_character_,
    pipe_name = NA_character_,
    frequency = NA_character_,
    start_time_raw = NA_character_,
    tz = NA_character_,
    hours = NULL,
    months = NULL,
    skip = NA,
    log_level = NA_character_,
    inputs = NULL,
    outputs = NULL,
    priority = Inf,
    flags = c(),
    labels = list(),
    cascade = character(),
    original_labels = list(),
    original_log_level = NA_character_,
    run_if = NULL,
    is_collect = FALSE,
    map = NULL,
    n_expected_iterations = NULL,

    # Transformed attributes
    days_of_week = NULL,
    days_of_month = NULL,
    frequency_n = NA_integer_,
    frequency_unit = NA_character_,

    # Dynamic attributes
    status = "Not Run",
    run_time_start = lubridate::NA_POSIXct_,
    returns = NULL,
    next_run = NULL,
    report_tz = "UTC",

    # Current time in the reporting timezone (that of the orchestrator's check_datetime)
    now_report = function() {
      lubridate::with_tz(lubridate::now(), private$report_tz)
    },
    errors = NULL,
    warnings = NULL,
    messages = NULL,
    sourced_context = NULL,

    # Resolve start_time for a given reference datetime.
    # All formats are parsed on demand via parse_maestro_start_time:
    # - Relative formats (HH:MM:SS, weekday, month-day): now anchors the result
    # - Absolute formats (YYYY-...): now is ignored by parse_maestro_start_time
    # - NA (no @maestroStartTime tag): floor now to the pipeline's frequency
    resolve_start_time = function(now) {
      if (!is.na(private$start_time_raw)) {
        return(parse_maestro_start_time(
          private$start_time_raw,
          tz = private$tz,
          now = lubridate::with_tz(now, private$tz)
        ))
      }

      # No start_time tag: floor now to the pipeline's frequency granularity
      lubridate::floor_date(
        lubridate::with_tz(now, private$tz),
        unit = switch(
          private$frequency_unit %n% "day",
          "year" = , "quarter" = "year",
          "month" = "month",
          "week"  = "week",
          "day"
        )
      )
    },

    escape_for_glue = function(msg) {
      msg <- trimws(msg)
      logger::skip_formatter(msg)
    },

    run_time_attributes = dplyr::tibble(
      internal_run_id = NA_character_,
      invoked = FALSE,
      success = NA,
      pipeline_started = lubridate::NA_POSIXct_,
      pipeline_ended = lubridate::NA_POSIXct_,
      errors = 0L,
      warnings = 0L,
      messages = 0L,
      run_id = NA_character_,
      input_run_id = NA_character_,
      lineage = NA_character_
    ),

    run_time_artifacts = list(),
    run_time_metrics = list(),

    insert_run_time_attributes = function(internal_run_id, attributes) {
      row_idx <- which(
        private$run_time_attributes$internal_run_id == internal_run_id
      )

      if (length(row_idx) == 0) {
        placeholder_idx <- which(is.na(
          private$run_time_attributes$internal_run_id
        ))

        if (length(placeholder_idx) > 0) {
          row_idx <- placeholder_idx[1]
          private$run_time_attributes$internal_run_id[
            row_idx
          ] <- internal_run_id
        } else {
          new_row <- dplyr::tibble(internal_run_id = internal_run_id)
          for (attr_name in names(attributes)) {
            new_row[[attr_name]] <- NA
          }
          private$run_time_attributes <- dplyr::bind_rows(
            private$run_time_attributes,
            new_row
          )
          row_idx <- nrow(private$run_time_attributes)
        }
      }

      for (i in seq_along(attributes)) {
        private$run_time_attributes[[names(attributes)[i]]][
          row_idx
        ] <- attributes[[i]]
      }
    },

    error_handler = function(internal_run_id = NULL) {
      function(e) {
        private$errors <- c(private$errors, e$message)
        private$status <- "Error"
        logger::log_error(
          private$escape_for_glue(conditionMessage(e)),
          namespace = private$pipe_name
        )
        run_time_end <- private$now_report()
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            pipeline_ended = run_time_end,
            success = FALSE,
            errors = 1L
          )
        )
      }
    },

    warning_handler = function(internal_run_id = NULL) {
      function(w) {
        warning_log <- logger::log_warn(
          private$escape_for_glue(conditionMessage(w)),
          namespace = private$pipe_name
        )
        private$warnings <- c(private$warnings, w$message)
        private$status <- "Warning"
        cur_n_warnings <- private$run_time_attributes$warnings[
          private$run_time_attributes$internal_run_id == internal_run_id
        ] %n%
          0L
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            warnings = cur_n_warnings + 1L
          )
        )
        invokeRestart("muffleWarning")
      }
    },

    message_handler = function(internal_run_id = NULL) {
      function(m) {
        message_log <- logger::log_info(
          private$escape_for_glue(conditionMessage(m)),
          namespace = private$pipe_name
        )
        private$messages <- c(private$messages, m$message)
        cur_n_messages <- private$run_time_attributes$messages[
          private$run_time_attributes$internal_run_id == internal_run_id
        ] %n%
          0L
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            messages = cur_n_messages + 1L
          )
        )
        invokeRestart("muffleMessage")
      }
    },

    pre_error_handler = function(internal_run_id) {
      function(e) {
        e$message <- paste("Error before pipeline execution:", e$message)
        private$errors <- c(private$errors, e$message)
        private$status <- "Error"
        logger::log_error(
          private$escape_for_glue(e$message),
          namespace = private$pipe_name
        )
        run_time_end <- private$now_report()
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            pipeline_ended = run_time_end,
            success = FALSE,
            errors = 1L
          )
        )
      }
    },

    cond_error_handler = function(internal_run_id) {
      function(e) {
        e$message <- paste("Error evaluating condition:", e$message)
        private$errors <- e
        private$status <- "Error"
        logger::log_error(
          private$escape_for_glue(
            "Error evaluating condition: {conditionMessage(e)}"
          ),
          namespace = private$pipe_name
        )
        run_time_end <- private$now_report()
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            invoked = TRUE,
            pipeline_ended = run_time_end,
            errors = 1L
          )
        )
      }
    },

    cond_warning_handler = function(internal_run_id) {
      function(w) {
        warning_log <- logger::log_warn(
          private$escape_for_glue(
            "Warning evaluating condition: {conditionMessage(w)}"
          ),
          namespace = private$pipe_name
        )
        w$message <- paste("Warned while evaluating condition:", w$message)
        private$warnings <- c(private$warnings, w$message)
        private$status <- "Warning"
        cur_n_warnings <- private$run_time_attributes$warnings[
          private$run_time_attributes$internal_run_id == internal_run_id
        ] %n%
          0L
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            warnings = cur_n_warnings + 1L
          )
        )
        invokeRestart("muffleWarning")
      }
    },

    cond_message_handler = function(internal_run_id) {
      function(m) {
        message_log <- logger::log_info(
          private$escape_for_glue(conditionMessage(m)),
          namespace = private$pipe_name
        )
        private$messages <- c(private$messages, m$message)
        cur_n_messages <- private$run_time_attributes$messages[
          private$run_time_attributes$internal_run_id == internal_run_id
        ] %n%
          0L
        private$insert_run_time_attributes(
          internal_run_id,
          list(
            messages = cur_n_messages + 1L
          )
        )
        invokeRestart("muffleMessage")
      }
    }
  )
)
