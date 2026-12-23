test_that("get_status returns a data.frame", {
  schedule <- build_schedule(test_path("test_pipelines_run_all_good"), quiet = TRUE)
  schedule <- run_schedule(schedule, orch_frequency = "hourly")

  expect_s3_class(
    get_status(schedule),
    "data.frame"
  )
}) |>
  suppressMessages()

test_that("errors if schedule is not a MaestroSchedule", {
  expect_error({
    get_status(iris)
  }, regexp = "Schedule must be an object")
})

test_that("get_status reports all timestamps in the timezone of check_datetime", {
  withr::with_tempdir({
    dir.create("pipelines")
    writeLines(
      "
      #' @maestroFrequency 1 hour
      #' @maestroTz America/Halifax
      tz_pipe <- function() NULL
      ",
      con = "pipelines/tz_pipe.R"
    )

    for (tzone in c("UTC", "America/Toronto")) {
      schedule <- build_schedule(quiet = TRUE)
      schedule <- run_schedule(
        schedule,
        orch_frequency = "1 hour",
        check_datetime = lubridate::floor_date(lubridate::now(tzone = tzone), "hour"),
        quiet = TRUE
      )
      status <- get_status(schedule)
      expect_equal(lubridate::tz(status$pipeline_started), tzone)
      expect_equal(lubridate::tz(status$pipeline_ended), tzone)
      expect_equal(lubridate::tz(status$next_run), tzone)
    }
  })
})
