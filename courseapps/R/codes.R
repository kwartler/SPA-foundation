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
#' @param outPath Character. Where to write the CSV of codes. If the file
#'   already exists, a date and time is added to the name instead of
#'   overwriting it.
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
  if (file.exists(outPath)) {
    # Never overwrite a file that may hold codes shown only once.
    stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
    outPath <- sub("(\\.csv)?$", paste0("_", stamp, ".csv"), outPath)
  } else {
    outPath <- outPath
  }
  utils::write.csv(issued, outPath, row.names = FALSE)
  newCodes <- sum(issued$code != "(unchanged)")
  message(newCodes, " new codes written to ", outPath, ". Keep this file private.")
  return(invisible(issued))
}

#' Get one person's access code in one line
#'
#' Creates (or replaces) the access code for a single person and prints it.
#' No CSV needed. Use it for yourself, your TA, or one late registration.
#' Running it again gives the person a new code and the old one stops working.
#'
#' @param studentId Character. A unique id, for example \code{"ted"} or a student's email.
#' @param name Character. Shown in the apps as "Signed in as ...".
#' @param role Character. \code{"student"}, \code{"ta"} or \code{"instructor"}
#'   (instructors skip the per student caps and the kill switch).
#' @param section Character. Optional section label.
#' @param email Character. Optional email.
#' @return Invisibly, the code (also printed).
#' @examples
#' \dontrun{
#' myCode <- issueSingleCode("ted", "Ted Kwartler", role = "instructor")
#' issueSingleCode("jdoe@g.harvard.edu", "Jane Doe")
#' }
#' @export
issueSingleCode <- function(studentId, name, role = "student", section = "", email = "") {
  one <- list(list(student_id = as.character(studentId), name = name, email = email,
                   section = as.character(section), role = role))
  txt <- adminCall("roster", "POST", list(students = one, reissue = TRUE))
  code <- jsonlite::fromJSON(txt)$issued$code[1]
  message("Access code for ", name, " (", studentId, "): ", code)
  return(invisible(code))
}
