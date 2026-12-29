# AI assisted with Claude
# Issue personal access codes for the course apps from a roster CSV.
#
# Roster CSV columns: student_id, name, email, section, role
#   role is "student" (default), "ta" or "instructor"
#
# Before running, set these in your R session (never save them in a script):
#   Sys.setenv(DMB_API = "https://api.yourdomain.com", DMB_ADMIN_TOKEN = "...")
#
# Output: a CSV with each student's code. Codes are shown ONCE by the server,
# so keep this file private (not in any repo) and send codes through Canvas.

library(jsonlite)
library(httr)

issueCodes <- function(rosterPath, outPath, reissue = FALSE) {
  api <- Sys.getenv("DMB_API")
  token <- Sys.getenv("DMB_ADMIN_TOKEN")
  if (api == "" || token == "") {
    stop("Set DMB_API and DMB_ADMIN_TOKEN with Sys.setenv() first.")
  } else {
    roster <- read.csv(rosterPath, stringsAsFactors = FALSE)
    if (!"role" %in% names(roster)) {
      roster$role <- "student"
    } else {
      roster$role[is.na(roster$role) | roster$role == ""] <- "student"
    }
    students <- vector("list", nrow(roster))
    for (i in 1:nrow(roster)) {
      students[[i]] <- list(student_id = as.character(roster$student_id[i]),
                            name = roster$name[i],
                            email = roster$email[i],
                            section = as.character(roster$section[i]),
                            role = roster$role[i])
    }
    body <- toJSON(list(students = students, reissue = reissue), auto_unbox = TRUE)
    res <- POST(paste0(api, "/api/admin/roster"),
                add_headers(Authorization = paste("Bearer", token)),
                content_type_json(), body = body)
    if (status_code(res) != 200) {
      stop(paste("Server returned", status_code(res), content(res, as = "text")))
    } else {
      issued <- fromJSON(content(res, as = "text", encoding = "UTF-8"))$issued
      write.csv(issued, outPath, row.names = FALSE)
      newCodes <- sum(issued$code != "(unchanged)")
      message(newCodes, " new codes written to ", outPath, ". Keep this file private.")
      return(invisible(issued))
    }
  }
}

# Example:
# issueCodes("roster_spring2027.csv", "~/Private/codes_spring2027.csv")
#
# Reissue every code (for example after a leak):
# issueCodes("roster_spring2027.csv", "~/Private/codes_reissued.csv", reissue = TRUE)
