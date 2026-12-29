# AI assisted with Claude
# Verify student JSON exports from any course app before grading.
#
# For every step in every file it checks:
#   1. the Worker signature on the usage record (Ed25519)
#   2. the prompt text matches the signed prompt hash
#   3. the response text matches the signed response hash
#   4. the record belongs to the student and app named in the file
#   5. sequence numbers and request ids are not duplicated (within and across files)
# and it recomputes the totals claimed in the file.
#
# Public keys: tools/public_keys.json maps key id (kid) to the base64url public key,
# for example {"2027s-1": "S1Qf..."}. Keep old keys so old exports still verify.
#
# Usage:
#   source("tools/verify_exports.R")
#   res <- verifyFolder("~/Grading/model-comparison", "tools/public_keys.json")
#   res$files      # one row per submission
#   res$steps      # one row per call, with the failing check if any

library(jsonlite)
library(openssl)
library(sodium)

b64urlToRaw <- function(x) {
  x <- gsub("-", "+", gsub("_", "/", x, fixed = TRUE), fixed = TRUE)
  pad <- (4 - nchar(x) %% 4) %% 4
  x <- paste0(x, strrep("=", pad))
  return(jsonlite::base64_dec(x))
}

sha256Text <- function(x) {
  if (is.null(x)) {
    x <- ""
  } else {
    x <- x
  }
  return(as.character(openssl::sha256(charToRaw(enc2utf8(x)))))
}

verifySig <- function(payload, sig, pubkeyRaw) {
  ok <- tryCatch({
    sodium::sig_verify(charToRaw(enc2utf8(payload)), jsonlite::base64_dec(sig), pubkeyRaw)
  }, error = function(e) {
    return(FALSE)
  })
  return(isTRUE(ok))
}

verifyFile <- function(path, keys) {
  bundle <- fromJSON(path, simplifyVector = FALSE)
  steps <- bundle$steps
  rows <- list()
  calls <- 0
  inTok <- 0
  outTok <- 0
  cost <- 0
  if (length(steps) > 0) {
    for (i in 1:length(steps)) {
      st <- steps[[i]]
      problem <- ""
      rec <- NULL
      if (is.null(st$signed) || is.null(st$signed$sig)) {
        problem <- "unsigned (own key or missing)"
      } else {
        kid <- st$signed$kid
        if (is.null(keys[[kid]])) {
          problem <- paste("unknown key id", kid)
        } else {
          pub <- b64urlToRaw(keys[[kid]])
          if (!verifySig(st$signed$payload, st$signed$sig, pub)) {
            problem <- "BAD SIGNATURE"
          } else {
            rec <- fromJSON(st$signed$payload, simplifyVector = FALSE)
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
        }
      }
      if (!is.null(rec)) {
        calls <- calls + 1
        inTok <- inTok + as.numeric(rec$input_tokens)
        outTok <- outTok + as.numeric(rec$output_tokens)
        cost <- cost + as.numeric(rec$cost_usd)
        reqId <- rec$request_id
        seqNo <- rec$seq
        model <- rec$model_used
      } else {
        reqId <- NA
        seqNo <- NA
        model <- ifelse(is.null(st$model), NA, st$model)
      }
      rows[[i]] <- data.frame(file = basename(path), student_id = ifelse(is.null(bundle$student_id), NA, bundle$student_id),
                              step = i, model = model, request_id = reqId, seq = ifelse(is.null(seqNo), NA, seqNo),
                              ok = problem == "", problem = problem, stringsAsFactors = FALSE)
    }
  } else {
    rows[[1]] <- data.frame(file = basename(path), student_id = ifelse(is.null(bundle$student_id), NA, bundle$student_id),
                            step = NA, model = NA, request_id = NA, seq = NA, ok = FALSE,
                            problem = "no steps", stringsAsFactors = FALSE)
  }
  stepDf <- do.call(rbind, rows)
  if (any(duplicated(stepDf$seq[!is.na(stepDf$seq)]))) {
    stepDf$problem[!is.na(stepDf$seq) & duplicated(stepDf$seq)] <- "duplicated step"
    stepDf$ok[stepDf$problem == "duplicated step"] <- FALSE
  } else {
    stepDf <- stepDf
  }
  claimed <- bundle$totals
  claimedCost <- ifelse(is.null(claimed$cost_usd), NA, as.numeric(claimed$cost_usd))
  fileRow <- data.frame(
    file = basename(path),
    student_id = ifelse(is.null(bundle$student_id), NA, bundle$student_id),
    student_name = ifelse(is.null(bundle$student_name), NA, bundle$student_name),
    app_id = ifelse(is.null(bundle$app_id), NA, bundle$app_id),
    key_mode = ifelse(is.null(bundle$key_mode), NA, bundle$key_mode),
    steps = length(steps),
    verified_steps = sum(stepDf$ok, na.rm = TRUE),
    failed_steps = sum(!stepDf$ok, na.rm = TRUE),
    verified_cost_usd = round(cost, 6),
    claimed_cost_usd = claimedCost,
    totals_match = isTRUE(all.equal(round(cost, 6), round(claimedCost, 6), tolerance = 1e-6)),
    exported_at = ifelse(is.null(bundle$exported_at), NA, bundle$exported_at),
    has_reflection = !is.null(bundle$reflection) && nchar(bundle$reflection) > 0,
    stringsAsFactors = FALSE
  )
  return(list(file = fileRow, steps = stepDf))
}

verifyFolder <- function(folder, keysPath = "tools/public_keys.json", outCsv = NULL) {
  keys <- fromJSON(keysPath, simplifyVector = FALSE)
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
                                      key_mode = NA, steps = NA, verified_steps = NA, failed_steps = 1,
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
    # The same signed call appearing in two different files means a shared export.
    if (!is.null(steps) && nrow(steps) > 0) {
      ids <- steps$request_id[!is.na(steps$request_id)]
      shared <- unique(ids[duplicated(ids)])
      steps$shared_call <- steps$request_id %in% shared
      for (i in 1:nrow(files)) {
        files$shared_calls[i] <- sum(steps$shared_call[steps$file == files$file[i]])
      }
    } else {
      steps <- steps
    }
    files$needs_review <- is.na(files$key_mode) | files$failed_steps > 0 | !files$totals_match | files$shared_calls > 0 | files$key_mode != "class"
    if (!is.null(outCsv)) {
      write.csv(files, outCsv, row.names = FALSE)
    } else {
      outCsv <- NULL
    }
    message(nrow(files), " files checked, ", sum(files$needs_review, na.rm = TRUE), " need review.")
    return(list(files = files, steps = steps))
  }
}
