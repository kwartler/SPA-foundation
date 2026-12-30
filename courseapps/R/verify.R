# AI assisted with Claude

#' Decode base64url text to raw bytes
#' @param x Character. base64url text (no padding needed).
#' @return Raw vector.
#' @keywords internal
b64urlToRaw <- function(x) {
  x <- gsub("-", "+", gsub("_", "/", x, fixed = TRUE), fixed = TRUE)
  pad <- (4 - nchar(x) %% 4) %% 4
  x <- paste0(x, strrep("=", pad))
  return(jsonlite::base64_dec(x))
}

#' SHA-256 of UTF-8 text as lowercase hex
#' @param x Character or NULL (treated as empty text).
#' @return Character hex digest.
#' @keywords internal
sha256Text <- function(x) {
  if (is.null(x)) {
    x <- ""
  } else {
    x <- x
  }
  return(as.character(openssl::sha256(charToRaw(enc2utf8(x)))))
}

#' Check an Ed25519 signature
#' @param payload Character. The exact signed text.
#' @param sig Character. Standard base64 signature.
#' @param pubkeyRaw Raw. 32 byte public key.
#' @return Logical.
#' @keywords internal
verifySig <- function(payload, sig, pubkeyRaw) {
  ok <- tryCatch({
    sodium::sig_verify(charToRaw(enc2utf8(payload)), jsonlite::base64_dec(sig), pubkeyRaw)
  }, error = function(e) {
    return(FALSE)
  })
  return(isTRUE(ok))
}

#' Load the public keys used to verify exports
#'
#' Reads a JSON file that maps key id (\code{kid}) to the base64url public key,
#' for example \code{{"2027s-1": "S1Qf..."}}, or asks the live Worker for its
#' current key when \code{path} is NULL. Keep old keys in the file so exports
#' from earlier terms still verify.
#'
#' @param path Character or NULL. Path to \code{public_keys.json}. NULL reads
#'   the current key from \code{COURSEAPPS_API}.
#' @return A named list of base64url public keys.
#' @export
loadPublicKeys <- function(path = NULL) {
  if (is.null(path)) {
    api <- Sys.getenv("COURSEAPPS_API")
    if (api == "") {
      stop("Give a keys file path, or set COURSEAPPS_API to read the live key.")
    } else {
      pk <- jsonlite::fromJSON(paste0(sub("/$", "", api), "/api/pubkey"))
      keys <- list()
      keys[[pk$kid]] <- pk$x
      return(keys)
    }
  } else {
    return(jsonlite::fromJSON(path, simplifyVector = FALSE))
  }
}

#' Verify one student export
#'
#' Checks every step's Worker signature (calls paid with the course key or with
#' the student's own key both carry one when routed through the Worker), that the prompt and response text
#' still match the signed hashes, that each record belongs to the student and
#' app named in the file, and that no step is duplicated. Recomputes the
#' totals from the signed records.
#'
#' @param path Character. Path to one exported \code{.json} file.
#' @param keys Named list of public keys from \code{\link{loadPublicKeys}}.
#' @return A list with \code{file} (one row summary data frame) and
#'   \code{steps} (one row per call with \code{ok} and \code{problem}).
#' @export
verifyFile <- function(path, keys) {
  bundle <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  steps <- bundle$steps
  sid <- ifelse(is.null(bundle$student_id), NA, bundle$student_id)
  rows <- list()
  cost <- 0
  if (length(steps) > 0) {
    for (i in 1:length(steps)) {
      st <- steps[[i]]
      problem <- ""
      rec <- NULL
      if (is.null(st$signed) || is.null(st$signed$sig)) {
        problem <- "unsigned (own key or missing)"
      } else if (is.null(keys[[st$signed$kid]])) {
        problem <- paste("unknown key id", st$signed$kid)
      } else if (!verifySig(st$signed$payload, st$signed$sig, b64urlToRaw(keys[[st$signed$kid]]))) {
        problem <- "BAD SIGNATURE"
      } else {
        rec <- jsonlite::fromJSON(st$signed$payload, simplifyVector = FALSE)
        if (sha256Text(st$messages_json) != rec$prompt_sha256) {
          problem <- "prompt text changed"
        } else if (sha256Text(st$response_text) != rec$response_sha256) {
          problem <- "response text changed"
        } else if (!identical(rec$student_id, bundle$student_id)) {
          problem <- "record belongs to another student"
        } else if (!identical(rec$app_id, bundle$app_id)) {
          problem <- "record from another app"
        } else {
          problem <- ""
        }
      }
      if (!is.null(rec)) {
        cost <- cost + as.numeric(rec$cost_usd)
        reqId <- rec$request_id
        keyMode <- ifelse(is.null(rec$key_mode), "class", rec$key_mode)
        seqNo <- ifelse(is.null(rec$seq), NA, rec$seq)
        model <- rec$model_used
      } else {
        reqId <- NA
        keyMode <- ifelse(is.null(st$key_mode), NA, st$key_mode)
        seqNo <- NA
        model <- ifelse(is.null(st$model), NA, st$model)
      }
      rows[[i]] <- data.frame(file = basename(path), student_id = sid, step = i, model = model,
                              request_id = reqId, seq = seqNo, key_mode = keyMode, ok = problem == "",
                              problem = problem, stringsAsFactors = FALSE)
    }
  } else {
    rows[[1]] <- data.frame(file = basename(path), student_id = sid, step = NA, model = NA,
                            request_id = NA, seq = NA, key_mode = NA, ok = FALSE, problem = "no steps",
                            stringsAsFactors = FALSE)
  }
  stepDf <- do.call(rbind, rows)
  dup <- !is.na(stepDf$seq) & duplicated(stepDf$seq)
  if (any(dup)) {
    stepDf$problem[dup] <- "duplicated step"
    stepDf$ok[dup] <- FALSE
  } else {
    stepDf <- stepDf
  }
  claimedCost <- ifelse(is.null(bundle$totals$cost_usd), NA, as.numeric(bundle$totals$cost_usd))
  fileRow <- data.frame(
    file = basename(path),
    student_id = sid,
    student_name = ifelse(is.null(bundle$student_name), NA, bundle$student_name),
    app_id = ifelse(is.null(bundle$app_id), NA, bundle$app_id),
    key_mode = ifelse(is.null(bundle$key_mode), NA, bundle$key_mode),
    steps = length(steps),
    verified_steps = sum(stepDf$ok, na.rm = TRUE),
    failed_steps = sum(!stepDf$ok, na.rm = TRUE),
    own_key_steps = sum(stepDf$key_mode %in% "own"),
    verified_cost_usd = round(cost, 6),
    claimed_cost_usd = claimedCost,
    totals_match = isTRUE(all.equal(round(cost, 6), round(claimedCost, 6), tolerance = 1e-6)),
    exported_at = ifelse(is.null(bundle$exported_at), NA, bundle$exported_at),
    has_reflection = !is.null(bundle$reflection) && nchar(bundle$reflection) > 0,
    stringsAsFactors = FALSE
  )
  return(list(file = fileRow, steps = stepDf))
}

#' Verify a folder of student exports before grading
#'
#' Runs \code{\link{verifyFile}} on every \code{.json} file in a folder and
#' also flags any signed call that appears in files from more than one
#' student (a shared export). One student's several files from one session are fine. Use the \code{needs_review} column to decide what to look at.
#'
#' @param folder Character. Folder of downloaded submissions.
#' @param keysPath Character or NULL. Path to \code{public_keys.json}; NULL
#'   reads the live key from \code{COURSEAPPS_API}.
#' @param outCsv Character or NULL. If given, the per file summary is written here.
#' @return A list with \code{files} (one row per submission, including
#'   \code{own_key_steps}, \code{shared_calls} and \code{needs_review}) and \code{steps} (one row per call).
#' @examples
#' \dontrun{
#' res <- verifyFolder("~/Grading/llmdif", "SPA-foundation/tools/public_keys.json")
#' subset(res$files, needs_review)
#' }
#' @export
verifyFolder <- function(folder, keysPath = NULL, outCsv = NULL) {
  keys <- loadPublicKeys(keysPath)
  paths <- list.files(folder, pattern = "\\.json$", full.names = TRUE)
  if (length(paths) == 0) {
    stop("No .json files in ", folder)
  } else {
    fileRows <- list()
    stepRows <- list()
    for (i in 1:length(paths)) {
      r <- tryCatch(verifyFile(paths[i], keys), error = function(e) {
        message("Could not read ", basename(paths[i]), ": ", conditionMessage(e))
        return(list(file = data.frame(file = basename(paths[i]), student_id = NA, student_name = NA, app_id = NA,
                                      key_mode = NA, steps = NA, verified_steps = NA, failed_steps = 1, own_key_steps = NA,
                                      verified_cost_usd = NA, claimed_cost_usd = NA, totals_match = FALSE,
                                      exported_at = NA, has_reflection = NA, stringsAsFactors = FALSE),
                    steps = NULL))
      })
      fileRows[[i]] <- r$file
      stepRows[[i]] <- r$steps
    }
    files <- do.call(rbind, fileRows)
    steps <- do.call(rbind, stepRows)
    files$shared_calls <- 0
    if (!is.null(steps) && nrow(steps) > 0) {
      # A call is shared only when files from different students carry it. One student
      # exporting several files from the same session (one per task or scenario) is fine.
      ok <- !is.na(steps$request_id)
      owners <- tapply(steps$student_id[ok], steps$request_id[ok], function(x) {
        return(length(unique(x)))
      })
      shared <- names(owners)[owners > 1]
      steps$shared_call <- steps$request_id %in% shared
      for (i in 1:nrow(files)) {
        files$shared_calls[i] <- sum(steps$shared_call[steps$file == files$file[i]])
      }
    } else {
      steps <- steps
    }
    files$needs_review <- is.na(files$steps) | files$failed_steps > 0 | !files$totals_match |
      files$shared_calls > 0
    if (!is.null(outCsv)) {
      utils::write.csv(files, outCsv, row.names = FALSE)
    } else {
      outCsv <- NULL
    }
    message(nrow(files), " files checked, ", sum(files$needs_review, na.rm = TRUE), " need review.")
    return(list(files = files, steps = steps))
  }
}
