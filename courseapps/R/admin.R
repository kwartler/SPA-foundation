# AI assisted with Claude

#' Call an admin endpoint of the course Worker
#'
#' Internal helper used by the other admin functions. Reads the Worker URL and
#' admin token from the environment variables \code{COURSEAPPS_API} and
#' \code{COURSEAPPS_ADMIN_TOKEN}.
#'
#' @param path Character. Path after \code{/api/admin/}, for example \code{"summary"}.
#' @param method Character. \code{"GET"} or \code{"POST"}.
#' @param body List or NULL. Sent as JSON for POST requests.
#' @return Character. The response body as text.
#' @keywords internal
adminCall <- function(path, method = "GET", body = NULL) {
  api <- Sys.getenv("COURSEAPPS_API")
  token <- Sys.getenv("COURSEAPPS_ADMIN_TOKEN")
  if (api == "" || token == "") {
    stop("Set COURSEAPPS_API and COURSEAPPS_ADMIN_TOKEN with Sys.setenv() first.")
  } else {
    url <- paste0(sub("/$", "", api), "/api/admin/", path)
    auth <- httr::add_headers(Authorization = paste("Bearer", token))
    if (method == "GET") {
      res <- httr::GET(url, auth)
    } else {
      res <- httr::POST(url, auth, httr::content_type_json(),
                        body = jsonlite::toJSON(body, auto_unbox = TRUE, null = "null"))
    }
    txt <- httr::content(res, as = "text", encoding = "UTF-8")
    if (httr::status_code(res) != 200) {
      stop(paste("Server returned", httr::status_code(res), txt))
    } else {
      return(txt)
    }
  }
}

#' Spend and activity per student
#'
#' Prints the class spend for today and the term, and returns one row per
#' student, highest spend first.
#'
#' @return A data frame with columns \code{student_id}, \code{name},
#'   \code{section}, \code{role}, \code{status}, \code{last_used_at},
#'   \code{calls}, \code{cost_usd}, \code{tokens} and \code{apps_used}.
#' @examples
#' \dontrun{
#' Sys.setenv(COURSEAPPS_API = "https://api.example.com", COURSEAPPS_ADMIN_TOKEN = "...")
#' spendSummary()
#' }
#' @export
spendSummary <- function() {
  out <- jsonlite::fromJSON(adminCall("summary"))
  message("Class spend today $", round(out$class_today_usd, 4), ", term $", round(out$class_term_usd, 4))
  return(out$students)
}

#' Every logged call as a data frame
#'
#' Downloads the usage log (one row per call). The log never contains prompt or
#' response text, only metadata and SHA-256 hashes.
#'
#' @param from Character. First day to include, \code{"YYYY-MM-DD"} (UTC).
#' @param to Character. Last day to include, \code{"YYYY-MM-DD"} (UTC).
#' @return A data frame with one row per call: request id, time, student,
#'   app, model, tokens, cost, latency, status and hashes.
#' @examples
#' \dontrun{
#' feb <- usageData("2027-02-01", "2027-02-28")
#' }
#' @export
usageData <- function(from = "0000-01-01", to = "9999-12-31") {
  txt <- adminCall(paste0("usage.csv?from=", from, "&to=", to))
  return(utils::read.csv(text = txt, stringsAsFactors = FALSE))
}

#' Current limits and switches
#'
#' @return A named list of settings: \code{kill_switch}, \code{term_end},
#'   \code{student_daily_cap_usd}, \code{student_term_cap_usd},
#'   \code{class_daily_cap_usd}, \code{class_term_cap_usd},
#'   \code{requests_per_minute}, \code{max_tokens_cap} and \code{max_body_bytes}.
#' @export
getSettings <- function() {
  return(jsonlite::fromJSON(adminCall("settings")))
}

#' Change limits without redeploying
#'
#' @param settings Named list of settings to change. Values are sent as text.
#'   See \code{\link{getSettings}} for the names.
#' @return Invisibly, the full settings list after the change.
#' @examples
#' \dontrun{
#' setSettings(list(student_term_cap_usd = "7.50", class_daily_cap_usd = "40"))
#' }
#' @export
setSettings <- function(settings) {
  out <- jsonlite::fromJSON(adminCall("settings", "POST", settings))
  return(invisible(out))
}

#' Pause or resume all student traffic
#'
#' Instructor codes keep working while the switch is on, so you can test.
#'
#' @param on Logical. \code{TRUE} pauses students, \code{FALSE} resumes.
#' @return Invisibly, the full settings list.
#' @export
killSwitch <- function(on = TRUE) {
  if (on) {
    val <- "1"
  } else {
    val <- "0"
  }
  out <- setSettings(list(kill_switch = val))
  message("Kill switch is now ", ifelse(on, "ON (students paused)", "OFF"))
  return(invisible(out))
}

#' Pause, revoke or reactivate one student's code
#'
#' @param studentId Character. The roster \code{student_id}.
#' @param status Character. \code{"active"}, \code{"suspended"} or \code{"revoked"}.
#' @return Invisibly, \code{TRUE} on success.
#' @export
setCodeStatus <- function(studentId, status) {
  if (!status %in% c("active", "suspended", "revoked")) {
    stop("status must be active, suspended or revoked")
  } else {
    adminCall("code/status", "POST", list(student_id = studentId, status = status))
    return(invisible(TRUE))
  }
}

#' Override one student's spending caps
#'
#' @param studentId Character. The roster \code{student_id}.
#' @param dailyCap Numeric. Daily cap in USD, or \code{NA} for the class default.
#' @param termCap Numeric. Term cap in USD, or \code{NA} for the class default.
#' @return Invisibly, \code{TRUE} on success.
#' @examples
#' \dontrun{
#' setStudentCaps("s123", termCap = 10)
#' }
#' @export
setStudentCaps <- function(studentId, dailyCap = NA, termCap = NA) {
  if (is.na(dailyCap)) {
    dailyCap <- NULL
  } else {
    dailyCap <- as.numeric(dailyCap)
  }
  if (is.na(termCap)) {
    termCap <- NULL
  } else {
    termCap <- as.numeric(termCap)
  }
  body <- list(student_id = studentId, daily_cap_usd = dailyCap, term_cap_usd = termCap)
  adminCall("caps", "POST", body)
  return(invisible(TRUE))
}

#' Check the model allowlist against OpenRouter
#'
#' Run at the start of term and after any change to \code{worker/src/config.js}.
#'
#' @return A data frame with one row per allowlisted model: \code{id},
#'   \code{available} (on OpenRouter today), live prices and configured prices
#'   (USD per million tokens).
#' @export
checkModels <- function() {
  return(jsonlite::fromJSON(adminCall("check-models"))$models)
}
