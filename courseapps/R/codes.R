# AI assisted with Claude

#' Issue access codes for the whole class
#'
#' Give it the students (emails or names) and it writes their codes to a CSV.
#' Safe to rerun with the full list: students who already have a code keep it
#' (shown as \code{"(unchanged)"}), so only late registrations get new ones.
#' Codes are shown once, so keep the file private and send codes through Canvas.
#' An existing output file is never overwritten; a date and time is added to the name.
#'
#' @param students Character vector of emails or names, or the path to a CSV
#'   whose first column holds them (for example the Canvas roster export).
#' @param outPath Character. Where to write the CSV of codes.
#' @return Invisibly, a data frame of \code{student} and \code{code}.
#' @examples
#' \dontrun{
#' issueCodes(c("jdoe@g.harvard.edu", "asmith@g.harvard.edu"), "~/Private/codes.csv")
#' issueCodes("~/Private/canvas_roster.csv", "~/Private/codes.csv")
#' }
#' @export
issueCodes <- function(students, outPath) {
  if (length(students) == 1 && file.exists(students)) {
    roster <- utils::read.csv(students, stringsAsFactors = FALSE)
    who <- as.character(roster[[1]])
  } else {
    who <- as.character(students)
  }
  who <- unique(trimws(who[!is.na(who) & trimws(who) != ""]))
  body <- vector("list", length(who))
  for (i in 1:length(who)) {
    body[[i]] <- list(student_id = who[i], name = who[i], role = "student")
  }
  txt <- adminCall("roster", "POST", list(students = body, reissue = FALSE))
  issued <- jsonlite::fromJSON(txt)$issued
  out <- data.frame(student = issued$student_id, code = issued$code, stringsAsFactors = FALSE)
  if (file.exists(outPath)) {
    stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
    outPath <- sub("(\\.csv)?$", paste0("_", stamp, ".csv"), outPath)
  } else {
    outPath <- outPath
  }
  utils::write.csv(out, outPath, row.names = FALSE)
  message(sum(out$code != "(unchanged)"), " new codes written to ", outPath, ". Keep this file private.")
  return(invisible(out))
}

#' Get one person's access code
#'
#' Creates (or replaces) the access code for one person and prints it.
#' Running it again gives that person a new code and the old one stops working.
#'
#' @param who Character. The person, for example \code{"Ted Kwartler"} or a
#'   student's email. Used to track their spending and to match their submissions.
#' @param instructor Logical. \code{TRUE} for you or your TA: skips the per
#'   student limits and the kill switch.
#' @return Invisibly, the code (also printed).
#' @examples
#' \dontrun{
#' issueSingleCode("Ted Kwartler", instructor = TRUE)
#' issueSingleCode("jdoe@g.harvard.edu")
#' }
#' @export
issueSingleCode <- function(who, instructor = FALSE) {
  if (instructor) {
    role <- "instructor"
  } else {
    role <- "student"
  }
  one <- list(list(student_id = as.character(who), name = as.character(who), role = role))
  txt <- adminCall("roster", "POST", list(students = one, reissue = TRUE))
  code <- jsonlite::fromJSON(txt)$issued$code[1]
  message("Access code for ", who, ": ", code)
  return(invisible(code))
}
