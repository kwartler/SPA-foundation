<!-- AI assisted with Claude -->
# courseapps

Instructor tools for the course LLM Worker in [SPA-foundation](https://github.com/kwartler/SPA-foundation): issue access codes, watch spend, change limits, and verify student exports before grading.

## Install

```r
# install.packages("remotes")
remotes::install_github("kwartler/SPA-foundation", subdir = "courseapps")
library(courseapps)
```

## Connect

Set these at the start of each session. Do not save the token in a script or `.Rprofile` that is synced or shared.

```r
Sys.setenv(COURSEAPPS_API = "https://api.yourdomain.com",
           COURSEAPPS_ADMIN_TOKEN = "your admin token")
```

## Functions

| Function | What it does |
|----------|--------------|
| `issueSingleCode(studentId, name, role)` | Get one person's code in one line (you, a TA, a late registration). Prints the code. |
| `issueCodes(rosterPath, outPath, reissue = FALSE)` | Create access codes from a roster CSV. Safe to rerun; existing students keep their codes. |
| `spendSummary()` | Spend and activity per student, plus class totals. |
| `usageData(from, to)` | Every call as a data frame (no prompt text). |
| `getSettings()` / `setSettings(list(...))` | Read or change caps without redeploying. |
| `killSwitch(TRUE / FALSE)` | Pause or resume all students (instructors still work). |
| `setCodeStatus(studentId, status)` | `"active"`, `"suspended"` or `"revoked"`. |
| `setStudentCaps(studentId, dailyCap, termCap)` | Per student cap override; `NA` returns to the default. |
| `checkModels()` | Which allowlisted models exist on OpenRouter, with live prices. |
| `loadPublicKeys(path)` | Public keys for verification (file, or the live Worker when `NULL`). |
| `verifyFile(path, keys)` | Check one export. |
| `verifyFolder(folder, keysPath, outCsv)` | Check a folder of exports; see the `needs_review` column. |

Every function has a help page, for example `?verifyFolder`.
