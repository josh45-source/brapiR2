# ---- Response Caching ----


#' Enable Response Caching
#'
#' Returns a new connection object with caching enabled. Cached responses
#' are stored as JSON files in the specified directory, keyed by URL, query
#' parameters and (hashed) token, so connections with different credentials
#' never share an entry.
#'
#' @inheritParams brapi_shared_params
#' @param dir Character. Directory to store cached responses.
#'   Defaults to R's per-user cache directory for brapiR2,
#'   `tools::R_user_dir("brapiR2", "cache")`.
#' @param ttl Numeric. Time-to-live for cached entries in seconds.
#'   Default 3600 (1 hour).
#'
#' @return A new `brapi_con` object with caching configured.
#'
#' @examples
#' con <- brapi_connection("https://test-server.brapi.org")
#' con <- brapi_cache_enable(con, dir = tempfile("brapi_cache_"), ttl = 7200)
#' con
#'
#' @export
brapi_cache_enable <- function(con, dir = NULL, ttl = 3600) {
  validate_con(con)

  if (is.null(dir)) {
    dir <- tools::R_user_dir("brapiR2", which = "cache")
  }

  if (!dir.exists(dir)) {
    dir.create(dir, recursive = TRUE)
  }

  con$cache <- list(dir = dir, ttl = ttl)
  cli_alert_success("Caching enabled at {.path {dir}} (TTL: {ttl}s)")
  con
}


#' Clear the Response Cache
#'
#' Removes all cached responses from the cache directory. Only brapiR2's
#' own cache files are removed; anything else in the directory is left
#' alone.
#'
#' @param con A [brapi_connection()] object with caching enabled.
#'
#' @return Invisibly returns `con`.
#'
#' @examples
#' con <- brapi_connection("https://test-server.brapi.org")
#' con <- brapi_cache_enable(con, dir = tempfile("brapi_cache_"))
#' brapi_cache_clear(con)
#'
#' @export
brapi_cache_clear <- function(con) {
  validate_con(con)

  if (is.null(con$cache)) {
    cli_alert_warning("Caching is not enabled on this connection.")
    return(invisible(con))
  }

  # Cache entries (<hash>.json) and any temporary file an interrupted
  # write left behind; nothing else.
  files <- list.files(
    con$cache$dir,
    pattern = "^([0-9a-f]{32}\\.json|brapi_cache_[0-9a-f]+)$",
    full.names = TRUE
  )
  if (length(files) > 0) {
    n <- sum(file.remove(files))
    cli_alert_success("Cleared {n} cached response(s).")
  } else {
    cli_alert_info("Cache is already empty.")
  }
  invisible(con)
}


#' Parallel Batch Fetching
#'
#' Fetches data from multiple BrAPI endpoints or IDs in parallel using
#' the `furrr` package. Useful for retrieving data across many studies,
#' trials, or germplasm records simultaneously.
#'
#' This function uses whatever `future` plan is already active when it is
#' called, and does not set or restore one itself. If you have not called
#' [future::plan()], `furrr::future_map_dfr()` falls back to
#' `future::sequential`, so nothing runs in parallel until you set a plan
#' yourself - call `future::plan(future::multisession, workers = N)` before
#' this function to fetch in parallel, and `future::plan(future::sequential)`
#' afterwards to shut the workers back down. Per the future package's
#' best-practices vignette, choosing the parallel backend is the caller's
#' decision: a package that sets and restores a plan on every call still
#' mutates session-wide state the caller did not ask it to touch, and can
#' silently replace a backend they configured deliberately.
#'
#' @inheritParams brapi_shared_params
#' @param .fn A brapiR2 function to call for each item
#'   (e.g. `brapi_study_data`).
#' @param ids Character vector. A set of IDs to iterate over.
#' @param .workers Deprecated. No longer used - the parallel backend is now
#'   the caller's choice, set via [future::plan()] before calling this
#'   function. Supplying a non-`NULL` value emits a deprecation warning and
#'   otherwise has no effect.
#' @param ... Additional arguments passed to `.fn`.
#'
#' @return A tibble with results from all IDs combined. A column whose type
#'   differs between IDs becomes character, or a list-column. IDs whose call
#'   failed are listed, with their error messages, in a tibble in the
#'   `"failed"` attribute (zero rows if none failed), and a warning names
#'   them.
#'
#' @examples
#' \donttest{
#' con <- brapi_connection("https://test-server.brapi.org")
#' if (brapi_ping(con)) {
#'   # Set the parallel backend yourself before calling; brapi_fetch_parallel()
#'   # uses whatever plan is active rather than setting one for you.
#'   future::plan(future::multisession, workers = 2)
#'   tryCatch({
#'     studies <- brapi_studies(con)
#'     if (nrow(studies) > 0) {
#'       study_ids <- head(studies$studyDbId, 3)
#'       all_data <- brapi_fetch_parallel(con, brapi_study_data, study_ids)
#'     }
#'   }, error = function(e) message(conditionMessage(e)))
#'   future::plan(future::sequential) # shut the workers back down when done
#' }
#' }
#'
#' @export
brapi_fetch_parallel <- function(con, .fn, ids, .workers = NULL, ...) {
  validate_con(con)

  if (!requireNamespace("furrr", quietly = TRUE) ||
        !requireNamespace("future", quietly = TRUE)) {
    cli_abort("Install {.pkg furrr} and {.pkg future} for parallel fetching.")
  }

  if (!is.null(.workers)) {
    cli_warn(c(
      "{.arg .workers} is deprecated and no longer has any effect.",
      "i" = "The parallel backend is now the caller's choice.",
      "i" = "Call {.fn future::plan} before {.fn brapi_fetch_parallel}."
    ))
  }

  cli_alert_info("Fetching {length(ids)} items...")

  # Each worker returns its result or its error, so one failure doesn't
  # stop the batch and the caller can see which IDs it lost.
  outcomes <- furrr::future_map(ids, function(id) {
    tryCatch(
      list(data = .fn(con, id, ...), error = NA_character_),
      error = function(e) list(data = NULL, error = conditionMessage(e))
    )
  })
  errors <- vapply(outcomes, `[[`, character(1), "error")
  ok <- is.na(errors)

  # Results from different IDs may disagree on a column's type.
  results <- bind_rows(unify_column_types(lapply(outcomes[ok], `[[`, "data")))
  failed <- tibble(id = as.character(ids[!ok]), error = errors[!ok])
  attr(results, "failed") <- failed

  cli_alert_success(
    "Fetched {nrow(results)} rows from {sum(ok)} of {length(ids)} IDs."
  )
  if (nrow(failed)) {
    cli_warn(c(
      "{nrow(failed)} of {length(ids)} IDs failed: {.val {failed$id}}.",
      "i" = "See {.code attr(result, \"failed\")} for each error."
    ))
  }
  results
}
