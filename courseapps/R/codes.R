# AI assisted with Claude

#' Issue personal access codes from a roster
#'
#' Sends the roster to the course Worker, which creates a code for each new
#' student and stores only a hash of it. Run it again any time: students who
#' already have a code keep it (shown as \code{"(unchanged)"}) unless
#' \code{reissue = TRUE}. Codes are shown once, so keep the output file private
#' (never in a repo) and send codes to students through Canvas.
#'
#' Needs \code{COURSEAPPS_API} and \code{COURSEAPPS_ADMIN_TOKEN} set with
#' \code{Sys.setenv()}.
#'
#' @param rosterPath Character. CSV with columns \code{student_id}, \code{name},
#'   \code{email}, \code{section} and optionally \code{role} (\code{"student"},
#'   \code{"ta"} or \code{"instructor"}; blank means student).
#' @param outPath Character. Where to write the CSV of codes.
#' @param reissue Logical. \code{TRUE} replaces the codes of every student in
#'   the roster (use a one row roster to reissue a single student).
#' @return Invisibly, a data frame with \code{student_id}, \code{name},
#'   \code{email} and \code{code}.
#' @examples
#' \dontrun{
#' Sys.setenv(COURSEAPPS_API = "https://api.example.com", COURSEAPPS_ADMIN_TOKEN = "...")
#' issueCodes("roster_spring2027.csv", "~/Private/codes_spring2027.csv")
#' }
#' @export
issueCodes <- function(rosterPath, outPath, reissue = FALSE) {
  roster <- utils::read.csv(rosterPath, stringsAsFactors = FALSE)
  if (!all(c("student_id", "name") %in% names(roster))) {
    stop("The roster needs at least student_id and name columns.")
  } else {
    roster <- roster
  }
  for (col in c("email", "section", "role")) {
    if (!col %in% names(roster)) {
      roster[[col]] <- ""
    } else {
      roster[[col]][is.na(roster[[col]])] <- ""
    }
  }
  roster$role[roster$role == ""] <- "student"
  students <- vector("list", nrow(roster))
  for (i in 1:nrow(roster)) {
    students[[i]] <- list(student_id = as.character(roster$student_id[i]),
                          name = roster$name[i],
                          email = roster$email[i],
                          section = as.character(roster$section[i]),
                          role = roster$role[i])
  }
  txt <- adminCall("roster", "POST", list(students = students, reissue = reissue))
  issued <- jsonlite::fromJSON(txt)$issued
  utils::write.csv(issued, outPath, row.names = FALSE)
  newCodes <- sum(issued$code != "(unchanged)")
  message(newCodes, " new codes written to ", outPath, ". Keep this file private.")
  return(invisible(issued))
}
