#' Class for a list of MaestroPipelines
#' A MaestroPipelineList is created when there are multiple maestro pipelines in a
#' single script
#' @keywords internal
MaestroPipelineList <- R6::R6Class(

  "MaestroPipelineList",

  public = list(

    #' @field MaestroPipelines list of pipelines
    #' @field n_pipelines number of pipelines in the list
    MaestroPipelines = list(),
    n_pipelines = 0L,

    #' @description
    #' Create a MaestroPipelineList object
    #' @param MaestroPipelines list of MaestroPipelines
    #' @param network initialize a network
    #' @return MaestroPipelineList
    initialize = function(MaestroPipelines = list(), network = NULL) {
      self$n_pipelines <- length(MaestroPipelines)
      self$MaestroPipelines <- MaestroPipelines
      private$network <- network
    },

    #' @description
    #' Print the MaestroPipelineList
    #' @return print
    print = function() {
      cli::cli_h3("Maestro Pipelines List with {length(self$MaestroPipelines)} pipeline{?s}")
    },

    #' @description
    #' Add pipelines to the list
    #' @param MaestroPipelines list of MaestroPipelines
    #' @return invisible
    add_pipelines = function(MaestroPipelines = NULL) {
      if (inherits(MaestroPipelines, "MaestroPipeline")) {
        self$n_pipelines <- self$n_pipelines + 1
        self$MaestroPipelines <- append(self$MaestroPipelines, MaestroPipelines)
      } else {
        purrr::walk(MaestroPipelines$MaestroPipelines, ~{
          self$n_pipelines <- self$n_pipelines + 1
          self$MaestroPipelines <- append(self$MaestroPipelines, .x)
        })
      }
      invisible()
    },

    #' @description
    #' Update pipelines in a list
    #' @param MaestroPipelines list of MaestroPipelines
    #' @return invisible
    update_pipelines = function(MaestroPipelines = NULL) {
      pipe_names <- self$get_pipe_names()
      if (inherits(MaestroPipelines, "MaestroPipeline")) {
        pipe_to_update_name <- MaestroPipelines$get_pipe_name()
        idx_to_update <- which(pipe_names == pipe_to_update_name)
        self$MaestroPipelines[[idx_to_update]] <- MaestroPipelines
      } else {
        purrr::walk(MaestroPipelines, ~{
          pipe_to_update_name <- .x$get_pipe_name()
          idx_to_update <- which(pipe_names == pipe_to_update_name)
          self$MaestroPipelines[[idx_to_update]] <- .x
        })
      }
      invisible()
    },
    
    #' @description
    #' Get names of the pipelines in the list arranged by priority
    #' @return character
    get_pipe_names = function() {
      purrr::map_chr(self$MaestroPipelines, ~.x$get_pipe_name())
    },

    #' @description
    #' Get a MaestroPipeline by its name
    #' @param pipe_name name of the pipeline
    #' @return MaestroPipeline
    get_pipe_by_name = function(pipe_name) {
      names <- self$get_pipe_names()
      name_idx <- which(names %in% pipe_name)
      if (length(name_idx) == 0) {
        cli::cli_abort("No pipeline named {pipe_name} in {.cls MaestroPipelineList}")
      }
      self$MaestroPipelines[[name_idx]]
    },

    #' @description
    #' Get a MaestroPipelineList with selected pipelines
    #' @param pipe_names names of the pipelines
    #' @return MaestroPipelineList
    get_pipes_by_name = function(pipe_names) {
      names <- self$get_pipe_names()
      names_idx <- which(names %in% pipe_names)
      if (length(names_idx) == 0) {
        cli::cli_abort("No pipelines named {pipe_names} in {.cls MaestroPipelineList}")
      }
      self$MaestroPipelines[names_idx]
    },

    #' @description
    #' Get priorities
    #' @return numeric
    get_priorities = function() {
      purrr::map_dbl(self$MaestroPipelines, ~.x$get_priority())
    },

    #' @description
    #' Get the schedule as a data.frame
    #' @return data.frame
    get_schedule = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_schedule()) |>
        purrr::list_rbind()
    },

    #' @description
    #' Set the reporting timezone on all pipelines
    #' @param tz timezone string
    #' @return invisible
    set_report_tz = function(tz) {
      purrr::walk(self$MaestroPipelines, ~.x$set_report_tz(tz))
      invisible()
    },

    #' @description
    #' Get a new MaestroPipelineList containing only those pipelines scheduled to run
    #' @param ... arguments passed to self$check_timeliness
    #' @return MaestroPipelineList
    get_timely_pipelines = function(...) {
      dots <- rlang::list2(...)
      timely_pipelines_idx <- do.call(self$check_timeliness, dots)
      MaestroPipelineList$new(self$MaestroPipelines[timely_pipelines_idx], network = private$network)
    },

    #' @description
    #' Get pipelines that are primary (i.e., don't have an inputting pipeline)
    #' @return list of MaestroPipelines
    get_primary_pipes = function() {
      network <- self$get_network()
      names <- self$get_pipe_names()
      primary_pipelines_idx <- which(!names %in% network$to)
      self$MaestroPipelines[primary_pipelines_idx]
    },

    #' @description
    #' Check whether pipelines in the list are scheduled to run based on orchestrator frequency and current time
    #' @param ... arguments passed to self$check_timeliness
    #' @return logical
    check_timeliness = function(...) {
      dots <- rlang::list2(...)
      purrr::map_lgl(self$MaestroPipelines, ~do.call(.x$check_timeliness, dots))
    },

    #' @description
    #' Get status of the pipelines as a data.frame
    #' @return data.frame
    get_status = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_status()) |>
        purrr::list_rbind()
    },

    #' @description
    #' Get list of errors from the pipelines
    #' @return list
    get_errors = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_errors()) |>
        purrr::set_names(self$get_pipe_names()) |> 
        purrr::discard(is.null)
    },

    #' @description
    #' Get list of warnings from the pipelines
    #' @return list
    get_warnings = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_warnings()) |>
        purrr::set_names(self$get_pipe_names()) |> 
        purrr::discard(is.null)
    },

    #' @description
    #' Get list of messages from the pipelines
    #' @return list
    get_messages = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_messages()) |>
        purrr::set_names(self$get_pipe_names()) |> 
        purrr::discard(is.null)
    },

    #' @description
    #' Get artifacts (return values) from the pipelines
    #' @return list
    get_artifacts = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_artifacts()) |>
        stats::setNames(self$get_pipe_names()) |>
        purrr::discard(is.null) |> 
        purrr::discard(~length(.x) == 0)
    },

    #' @description
    #' Get run sequences from the pipelines
    #' @param n optional sequence limit
    #' @param min_datetime optional minimum datetime
    #' @param max_datetime optional maximum datetime
    #' @return list
    get_run_sequences = function(n = NULL, min_datetime = NULL, max_datetime = NULL) {
      purrr::map(self$MaestroPipelines, ~.x$get_run_sequence(n = n, min_datetime = min_datetime, max_datetime = max_datetime)) |>
        stats::setNames(self$get_pipe_names()) |>
        purrr::discard(is.null)
    },

    #' @description
    #' Get the flags of the pipelines as a named list
    #' @return list
    get_flags = function() {
      purrr::map(self$MaestroPipelines, ~.x$get_flags()) |>
        stats::setNames(self$get_pipe_names())
    },

    #' @description
    #' Get the labels of the pipelines as a data.frame
    #' @return data.frame
    get_labels = function() {
      purrr::map(self$MaestroPipelines, ~{
        .x$get_labels() |> 
          dplyr::mutate(pipe_name = .x$get_pipe_name(), .before = 0)
      }) |>
        purrr::list_rbind()
    },

    #' @description
    #' Get the metrics of the pipelines (recorded via `update_metric()`) as a data.frame
    #' @return data.frame
    get_metrics = function() {
      purrr::map(self$MaestroPipelines, ~{
        .x$get_metrics() |>
          dplyr::mutate(pipe_name = .x$get_pipe_name(), .before = 0)
      }) |>
        purrr::list_rbind()
    },

    #' @description
    #' Get the network structure as a edge list
    #' @return data.frame
    get_network = function() {
      if (!is.null(private$network)) return(private$network)

      network <- dplyr::tibble(
        from = character(),
        to = character()
      )

      if (length(self$MaestroPipelines) > 0) {
        network <- purrr::map(self$MaestroPipelines, ~{
          network_dat <- dplyr::tibble(
            from = character(),
            to = character()
          )
          to <- .x$get_outputs()
          from <- .x$get_inputs()
          this <- .x$get_pipe_name()
          if (!is.null(to)) {
            network_dat <- network_dat |>
              dplyr::bind_rows(
                dplyr::tibble(
                  from = this,
                  to = to
                )
              )
          }

          if (!is.null(from)) {
            network_dat <- network_dat |>
              dplyr::bind_rows(
                dplyr::tibble(
                  from = from,
                  to = this
                )
              )
          }
          network_dat
        }) |>
          purrr::list_rbind() |>
          dplyr::distinct(from, to)
      }

      private$network <- network
      network
    },

    #' @description
    #' Validates whether all inputs and outputs exist and that the network is a valid DAG
    #' @return warning or invisible
    validate_network = function() {

      pipe_names <- self$get_pipe_names()

      inputs <- purrr::map(self$MaestroPipelines, ~.x$get_inputs()) |>
        purrr::set_names(pipe_names) |>
        purrr::keep(~!is.null(.x))

      outputs <- purrr::map(self$MaestroPipelines, ~.x$get_outputs()) |>
        purrr::set_names(pipe_names) |>
        purrr::keep(~!is.null(.x))

      if (length(inputs) > 0) {
        withCallingHandlers({
          purrr::iwalk(inputs, ~{
            if (!all(.x %in% pipe_names)) {
              invalid <- .x[which(!.x %in% pipe_names)]
              cli::cli_abort(
                "Pipeline {.pkg {.y}} references non-existent input pipeline{?s} {.pkg {invalid}}.",
                call = NULL
              )
            }
          })
        }, purrr_error_indexed = function(err) {
          rlang::cnd_signal(err$parent)
        })
      }

      if (length(outputs) > 0) {
        withCallingHandlers({
          purrr::iwalk(outputs, ~{
            if (!all(.x %in% pipe_names)) {
              invalid <- .x[which(!.x %in% pipe_names)]
              cli::cli_abort(
                "Pipeline {.pkg {.y}} references non-existent output pipeline{?s} {.pkg {invalid}}.",
                call = NULL
              )
            }
          })
        }, purrr_error_indexed = function(err) {
          rlang::cnd_signal(err$parent)
        })
      }

      withCallingHandlers({
        purrr::walk(self$MaestroPipelines, ~{
          pipe <- .x
          if (pipe$get_is_collect()) {
            n <- length(pipe$get_inputs())
            if (n < 2L) {
              single_is_iter <- n == 1L &&
                pipe$get_inputs()[[1]] %in% pipe_names &&
                self$get_pipe_by_name(pipe$get_inputs()[[1]])$get_is_map()
              if (!single_is_iter) {
                cli::cli_abort(
                  "Pipeline {.pkg {pipe$get_pipe_name()}} uses {.code collect()} but references {n} input{?s}. {.code collect()} requires at least two input pipelines or a single {.code maestroMap} pipeline.",
                  call = NULL
                )
              }
            }
          }
        })
      }, purrr_error_indexed = function(err) {
        rlang::cnd_signal(err$parent)
      })

      network <- self$get_network()

      if (nrow(network) > 0) {

        # Ensure that the outputs and inputs are reflected in the pipelines
        purrr::walk2(network$from, network$to, ~{
          from_pipe <- self$get_pipe_by_name(.x)
          to_pipe <- self$get_pipe_by_name(.y)

          cur_inputs <- to_pipe$get_inputs()
          cur_outputs <- from_pipe$get_outputs()

          from_pipe$update_outputs(unique(c(cur_outputs, .y)))
          to_pipe$update_inputs(unique(c(cur_inputs, .x)))
        })

        if (!is_valid_dag(network)) {
          cli::cli_abort(
            "Invalid DAG detected. Ensure there are no cycles in the DAG.",
            call = NULL
          )
        }
      }
    },

    #' @description
    #' Runs all the pipelines in the list
    #' @param ... arguments passed to MaestroPipeline$run
    #' @param cores if using multicore number of cores to run in (uses `furrr`)
    #' @param pipes_to_run an optional vector of pipe names to run. If `NULL` defaults to all primary pipelines
    #'
    #' @return invisible
    run = function(..., cores = 1L, pipes_to_run = NULL) {
      dots <- rlang::list2(...)

      # Parallelization
      mapper_fun <- function(...) {
        purrr::map(...)
      }

      if (cores > 1) {
        mapper_fun <- function(...) {
          furrr::future_map(
            ..., 
            .options = furrr::furrr_options(
              packages = c("maestro", "logger"),
              stdout = FALSE, 
              seed = NULL
            )
          )
        }
      }

      if (is.null(pipes_to_run)) {
        pipes_to_run <- self$get_primary_pipes()
      } else {
        pipes_to_run <- self$get_pipes_by_name(pipes_to_run)
      }
      network <- self$get_network()

      run_pipe <- function(
        pipe, 
        .input = NULL, 
        depth = -1, 
        input_run_id = NA_character_, 
        run_results = list(),
        lineage = character(),
        iter = NULL,
        pre_error = NULL,
        ...
      ) {

        run_id <- make_id()
        depth <- min(depth + 1, 6)
        
        tryCatch({
          do.call(
            pipe$run, 
            append(
              dots, 
              list(
                .input = .input, 
                run_id = run_id, 
                input_run_id = input_run_id,
                depth = depth,
                lineage = lineage,
                iter = iter,
                pre_error = pre_error
              )
            )
          )
        }, error = \(e) {
          return(pipe)
        })
        
        lineage <- append(lineage, pipe$get_pipe_name())
        run_results <- append(run_results, pipe)
        
        .input <- pipe$get_returns()
        out_names <- network$to[network$from == pipe$get_pipe_name()]
        
        if (pipe$get_status_chr() %in% c("Error", "Not Run")) {
          return(run_results)
        }
        
        if (length(out_names) == 0) return(run_results)

        for (i in out_names) {
          pipe <- self$get_pipe_by_name(i)

          # For collect() fan-in, resolve_collect_input checks all readiness
          collect_input <- NULL
          if (pipe$get_is_collect()) {
            if (pipe$get_status_chr() != "Not Run") next
            collect_input <- private$resolve_collect_input(pipe, network)
            if (is.null(collect_input)) next
          }

          # Use the collected named list as .input when this is a collect pipe,
          # otherwise fall through to the normal .input from the current pipe.
          effective_input <- if (!is.null(collect_input)) collect_input else .input

          if (pipe$get_is_map()) {
            pre_error <- NULL
            map_over <- pipe$get_map()
            scatter_vec <- purrr::map(
              stats::setNames(map_over, map_over),
              \(expr) eval(str2lang(expr), envir = list(.input = effective_input))
            )
            fields <- sub("^\\.input\\$", "", names(scatter_vec))

            if (length(map_over) == 1 && trimws(map_over) == ".input") {
              scatter_vec <- scatter_vec[[1]]
              iter_names <- as.character(seq_len(length(scatter_vec)))
              scatter_input <- purrr::map(scatter_vec, ~.x) |> 
                stats::setNames(iter_names)

            } else {
              vec_lengths <- lengths(scatter_vec)
              non_scalar_lengths <- unique(vec_lengths[vec_lengths > 1])
              if (length(non_scalar_lengths) > 1) {
                pre_error <- simpleError(
                  paste0(
                    "@maestroMap vectors must all be the same length or length 1. ",
                    "Got lengths: ",
                    paste(paste0(fields, "=", vec_lengths), collapse = ", ")
                  )
                )
              }

              # Check for any NULL results (field not found)
              null_fields <- names(scatter_vec)[purrr::map_lgl(scatter_vec, is.null)]
              if (length(null_fields) > 0) {
                bad_fields <- sub("^\\.input\\$", "", null_fields)
                pre_error <- simpleError(
                  paste0(
                    "Field(s) '", paste(bad_fields, collapse = "', '"),
                    "' specified in @maestroMap not found in ",
                    "the output of the upstream pipeline."
                  )
                )
              }

              if (is.null(pre_error)) {
                n_iter <- max(vec_lengths)
                # Recycle length-1 vectors
                scatter_vec <- purrr::map(scatter_vec, \(v) if (length(v) == 1) rep(v, n_iter) else v)

                iter_names <- as.character(seq_len(n_iter))
                scatter_input <- purrr::map(seq_len(n_iter), \(i) {
                  inp <- effective_input
                  for (f in seq_along(fields)) {
                    inp[[fields[[f]]]] <- scatter_vec[[f]][[i]]
                  }
                  inp
                }) |>
                  stats::setNames(iter_names)
              } else {
                scatter_input <- list(structure(list("0"), names = "N"))
              }              
            }

            pipe$set_n_expected_iterations(length(scatter_input))
            purrr::iwalk(scatter_input, ~{
              res <- run_pipe(
                pipe,
                .input = .x,
                depth = depth,
                run_id = run_id,
                input_run_id = run_id,
                run_results = run_results,
                lineage = lineage,
                iter = .y,
                pre_error = pre_error
              )

              run_results <<- append(run_results, res)
            })
          } else if (pipe$get_is_collect()) {
            in_names <- network$from[network$to == pipe$get_pipe_name()]
            in_pipes  <- purrr::map(in_names, self$get_pipe_by_name)
            collect_input_run_id <- purrr::map(in_pipes, ~{
              st <- .x$get_status()
              st$run_id[!is.na(st$run_id) & st$success]
            }) |>
              purrr::list_c() |>
              paste(collapse = ", ")

            collect_lineage_prefix <- purrr::map(in_pipes, ~{
              st <- .x$get_status()
              st$lineage[!is.na(st$lineage) & st$success]
            }) |>
              purrr::list_c() |>
              unique() |>
              paste(collapse = "&")

            run_results <- run_pipe(
              pipe,
              .input = effective_input,
              depth = depth,
              input_run_id = collect_input_run_id,
              run_results = run_results,
              lineage = collect_lineage_prefix,
              pre_error = pre_error
            )
          } else {
            run_results <- run_pipe(
              pipe,
              .input = effective_input,
              depth = depth,
              run_id = run_id,
              input_run_id = run_id,
              run_results = run_results,
              lineage = lineage,
              pre_error = pre_error
            )
          }
        }

        run_results
      }
      
      # Run the pipelines
      run_res <- mapper_fun(
        pipes_to_run,
        purrr::safely(~{
          run_pipe(
            .x, 
            run_results = list(),
            lineage = character()
          )
        }, quiet = TRUE)
      )

      purrr::map(run_res, "result") |>
        purrr::list_flatten()
    },

    #' @description
    #' Run any collect pipelines that are ready but were skipped during a
    #' parallel run. Called on the main process after update_pipelines() has
    #' synced worker state back. Uses run_pipe internally so that the collect
    #' pipe's own downstream outputs are recursed into normally.
    #' @param ... arguments forwarded to MaestroPipeline$run (same dots as run())
    #' @return list of MaestroPipeline objects that were run
    run_pending_collects = function(...) {
      dots <- rlang::list2(...)
      network <- self$get_network()

      collect_pipes <- purrr::keep(self$MaestroPipelines, ~.x$get_is_collect())
      pending <- purrr::keep(collect_pipes, ~.x$get_status_chr() == "Not Run")
      if (length(pending) == 0) return(invisible(list()))

      run_pipe <- function(
        pipe,
        .input = NULL,
        depth = -1,
        input_run_id = NA_character_,
        run_results = list(),
        lineage = character(),
        iter = NULL,
        pre_error = NULL,
        ...
      ) {
        run_id <- make_id()
        depth <- min(depth + 1, 6)

        tryCatch({
          do.call(
            pipe$run,
            append(
              dots,
              list(
                .input = .input,
                run_id = run_id,
                input_run_id = input_run_id,
                depth = depth,
                lineage = lineage,
                iter = iter,
                pre_error = pre_error
              )
            )
          )
        }, error = \(e) return(pipe))

        lineage <- append(lineage, pipe$get_pipe_name())
        run_results <- append(run_results, pipe)

        .input <- pipe$get_returns()
        out_names <- network$to[network$from == pipe$get_pipe_name()]

        if (pipe$get_status_chr() %in% c("Error", "Not Run")) return(run_results)
        if (length(out_names) == 0) return(run_results)

        for (i in out_names) {
          pipe <- self$get_pipe_by_name(i)

          collect_input <- NULL
          if (pipe$get_is_collect()) {
            if (pipe$get_status_chr() != "Not Run") next
            collect_input <- private$resolve_collect_input(pipe, network)
            if (is.null(collect_input)) next
          }

          effective_input <- if (!is.null(collect_input)) collect_input else .input

          run_results <- run_pipe(
            pipe,
            .input = effective_input,
            depth = depth,
            input_run_id = run_id,
            run_results = run_results,
            lineage = lineage
          )
        }

        run_results
      }

      purrr::map(pending, ~{
        collect_input <- private$resolve_collect_input(.x, network)
        if (is.null(collect_input)) return(list())
        in_names <- network$from[network$to == .x$get_pipe_name()]
        in_pipes  <- purrr::map(in_names, self$get_pipe_by_name)
        collect_input_run_id <- purrr::map(in_pipes, ~{
          st <- .x$get_status()
          st$run_id[!is.na(st$run_id) & st$success]
        }) |>
          purrr::list_c() |>
          paste(collapse = ", ")
        collect_lineage_prefix <- purrr::map(in_pipes, ~{
          st <- .x$get_status()
          st$lineage[!is.na(st$lineage) & st$success]
        }) |>
          purrr::list_c() |>
          unique() |>
          paste(collapse = "&")
        run_pipe(
          .x,
          .input = collect_input,
          input_run_id = collect_input_run_id,
          run_results = list(),
          lineage = collect_lineage_prefix
        )
      }) |>
        purrr::list_flatten()
    },
    
    #' @description
    #' Resets the run time attributes
    reset_pipelines = function() {
      purrr::walk(self$MaestroPipelines, ~.x$reset_run_time_attributes())
    },

    #' @description
    #' Propagate \code{@maestroCascadeTags} metadata through the DAG.
    #' For each pipeline that declares a non-empty cascade vector, the selected
    #' tag types (label, flags, loglevel) are applied to every downstream
    #' pipeline in topological order (root to leaves) so that the nearest
    #' ancestor wins on conflict.
    #' @return invisible
    apply_cascade = function() {
      network <- self$get_network()
      pipe_names <- self$get_pipe_names()

      cascade_sources <- purrr::keep(
        self$MaestroPipelines,
        ~length(.x$get_cascade()) > 0
      )

      if (length(cascade_sources) == 0) return(invisible())

      # Process sources in topological order (root → leaves)
      topo_order <- private$topo_sort(pipe_names, network)
      cascade_names <- purrr::map_chr(cascade_sources, ~.x$get_pipe_name())
      ordered_cascade_names <- topo_order[topo_order %in% cascade_names]

      purrr::walk(ordered_cascade_names, ~{
        source_name <- .x
        source_pipe <- self$get_pipe_by_name(source_name)
        cascade_types <- source_pipe$get_cascade()

        downstream_names <- private$get_downstream_names(source_name, network)
        if (length(downstream_names) == 0) return(invisible())

        purrr::walk(downstream_names, ~{
          target_pipe <- self$get_pipe_by_name(.x)

          if ("label" %in% cascade_types) {
            source_labels_df <- source_pipe$get_labels()
            if (nrow(source_labels_df) > 0) {
              source_label_pairs <- purrr::map(
                seq_len(nrow(source_labels_df)),
                ~c(source_labels_df$label[.x], source_labels_df$value[.x])
              )
              target_pipe$update_labels(source_label_pairs)
            }
          }

          if ("flags" %in% cascade_types) {
            source_flags <- source_pipe$get_flags()
            if (length(source_flags) > 0) {
              target_pipe$update_flags(source_flags)
            }
          }

          if ("loglevel" %in% cascade_types) {
            source_log_level <- source_pipe$get_schedule()$log_level
            if (!is.na(source_log_level) && source_log_level != "INFO") {
              target_pipe$update_log_level(source_log_level)
            }
          }
        })
      })

      invisible()
    }
  ),

  private = list(
    network = NULL,

    # BFS from pipe_name; returns names of all reachable downstream nodes.
    get_downstream_names = function(pipe_name, network) {
      visited <- character()
      queue <- pipe_name
      while (length(queue) > 0) {
        current <- queue[1]
        queue <- queue[-1]
        children <- network$to[network$from == current]
        new_children <- setdiff(children, c(visited, pipe_name))
        visited <- c(visited, new_children)
        queue <- c(queue, new_children)
      }
      visited
    },

    # Kahn's algorithm topological sort; isolated nodes appended at the end.
    topo_sort = function(pipe_names, network) {
      in_degree <- stats::setNames(integer(length(pipe_names)), pipe_names)
      for (edge_to in network$to) {
        if (edge_to %in% pipe_names) {
          in_degree[edge_to] <- in_degree[edge_to] + 1L
        }
      }
      queue <- names(in_degree)[in_degree == 0L]
      result <- character()
      while (length(queue) > 0) {
        node <- queue[1]
        queue <- queue[-1]
        result <- c(result, node)
        children <- network$to[network$from == node]
        for (child in children) {
          in_degree[child] <- in_degree[child] - 1L
          if (in_degree[child] == 0L) {
            queue <- c(queue, child)
          }
        }
      }
      c(result, setdiff(pipe_names, result))
    },

    resolve_collect_input = function(pipe, network) {
      i <- pipe$get_pipe_name()
      in_names <- network$from[network$to == i]
      in_pipes <- purrr::map(in_names, self$get_pipe_by_name) |>
        stats::setNames(in_names)

      # All non-iter inputs must have succeeded
      non_iter_not_ready <- purrr::map_lgl(in_pipes, ~{
        !.x$get_is_map() && .x$get_status_chr() != "Success"
      })
      if (any(non_iter_not_ready)) return(NULL)

      # iter inputs must have all iterations finished (succeeded or errored)
      iter_not_ready <- purrr::map_lgl(in_pipes, ~{
        if (!.x$get_is_map()) return(FALSE)

        expected_n <- .x$get_n_expected_iterations()
        if (is.null(expected_n)) {

          scatter_source_name <- network$from[network$to == .x$get_pipe_name()]
          if (length(scatter_source_name) == 0) return(FALSE)
          scatter_source <- self$get_pipe_by_name(scatter_source_name[[1]])
          expected_n <- length(scatter_source$get_returns())
        }
        finished_n <- .x$get_n_invocations()
        finished_n < expected_n
      })
      if (any(iter_not_ready)) return(NULL)

      # Skip if every iteration of every iter input errored
      iter_all_failed <- purrr::map_lgl(in_pipes, ~{
        .x$get_is_map() && .x$get_n_artifacts() == 0L
      })
      if (any(iter_all_failed)) return(NULL)

      purrr::map(in_pipes, ~{
        if (.x$get_is_map()) .x$get_all_returns() else .x$get_returns()
      }) |>
        stats::setNames(in_names)
    }
  )
)
