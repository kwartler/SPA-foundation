# AI assisted with Claude
# Instructor helpers for the course Worker: spend summary, usage export,
# limits, kill switch and individual code status.
#
#   Sys.setenv(DMB_API = "https://api.yourdomain.com", DMB_ADMIN_TOKEN = "...")
#   source("tools/admin.R")

library(jsonlite)
library(httr)

adminCall <- function(path, method = "GET", body = NULL) {
  api <- Sys.getenv("DMB_API")
  token <- Sys.getenv("DMB_ADMIN_TOKEN")
  if (api == "" || token == "") {
    stop("Set DMB_API and DMB_ADMIN_TOKEN with Sys.setenv() first.")
  } else {
    url <- paste0(api, "/api/admin/", path)
    auth <- add_headers(Authorization = paste("Bearer", token))
    if (method == "GET") {
      res <- GET(url, auth)
    } else {
      res <- POST(url, auth, content_type_json(), body = toJSON(body, auto_unbox = TRUE, null = "null"))
    }
    txt <- content(res, as = "text", encoding = "UTF-8")
    if (status_code(res) != 200) {
      stop(paste("Server returned", status_code(res), txt))
    } else {
      return(txt)
    }
  }
}

# Per student spend and activity, highest spend first.
spendSummary <- function() {
  out <- fromJSON(adminCall("summary"))
  message("Class spend today $", round(out$class_today_usd, 4), ", term $", round(out$class_term_usd, 4))
  return(out$students)
}

# Every call as a data frame (no prompt text). Dates are "YYYY-MM-DD".
usageData <- function(from = "0000-01-01", to = "9999-12-31") {
  txt <- adminCall(paste0("usage.csv?from=", from, "&to=", to))
  return(read.csv(text = txt, stringsAsFactors = FALSE))
}

getSettings <- function() {
  return(fromJSON(adminCall("settings")))
}

# Example: setSettings(list(student_term_cap_usd = "7.50", class_daily_cap_usd = "40"))
setSettings <- function(settings) {
  return(fromJSON(adminCall("settings", "POST", settings)))
}

killSwitch <- function(on = TRUE) {
  if (on) {
    val <- "1"
  } else {
    val <- "0"
  }
  invisible(setSettings(list(kill_switch = val)))
  message("Kill switch is now ", ifelse(on, "ON (students paused)", "OFF"))
}

# status is "active", "suspended" or "revoked"
setCodeStatus <- function(studentId, status) {
  invisible(adminCall("code/status", "POST", list(student_id = studentId, status = status)))
}

# Per student cap override. Use NA to go back to the class default.
setStudentCaps <- function(studentId, dailyCap = NA, termCap = NA) {
  if (is.na(dailyCap)) {
    dailyCap <- NULL
  } else {
    dailyCap <- dailyCap
  }
  if (is.na(termCap)) {
    termCap <- NULL
  } else {
    termCap <- termCap
  }
  body <- list(student_id = studentId, daily_cap_usd = dailyCap, term_cap_usd = termCap)
  invisible(adminCall("caps", "POST", body))
}

# Which allowlisted models exist on OpenRouter today, with live prices.
checkModels <- function() {
  return(fromJSON(adminCall("check-models"))$models)
}
