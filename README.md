<!-- AI assisted with Claude -->
# SPA-foundation

Shared foundation for the homework websites in CSCI E-96 Data Mining for Business (Spring 2027). Each website is its own repo and domain. This repo holds the pieces they all share, plus the one Cloudflare Worker they all call.

A project by [Ted Kwartler](https://tedkwartler.com/).

## What is here

| Path | What it is |
|------|------------|
| `worker/` | The course LLM proxy (Cloudflare Worker + D1). Holds the OpenRouter key as a secret, checks each student's access code, enforces budgets, logs usage (no prompt text) and signs every call. |
| `shared/dmb-kit.js` | Front end kit every app copies: access code or own key, model list, streaming chat, cost meter, session saved in the browser, JSON export. |
| `shared/dmb-theme.css` | Shared look matching tedkwartler.com (dark, lime and magenta). No university name or logo. |
| `template/index.html` | Starter page for a new app: SEO head, JSON-LD, byline, static About and FAQ, footer link to tedkwartler.com. |
| `template/llms.txt` | Starter llms.txt for AI agents and browsers: summary, how it works, FAQ, links. Keep it at the topic level. |
| `courseapps/` | R package for the instructor: issue codes, spend summary, usage data, caps, kill switch, code status, and verifying student exports before grading. Install with `remotes::install_github("kwartler/SPA-foundation", subdir = "courseapps")`. Every function has a help page. |
| `tools/make_signing_key.mjs` | Generate the Ed25519 signing key. |
| `tools/public_keys.json` | Public keys by key id, used by the verifier. |

## How it fits together

```
student browser (llmaid.com, modelduel.com, ...)
   |  access code (from Canvas), never the real key
   v
course Worker (api.<your domain>)  --- OpenRouter key (secret) --->  OpenRouter
   |  checks code, caps, model allowlist
   |  logs usage to D1 (model, tokens, cost, time; no prompt text)
   v
signed usage record returned with every answer, saved in the student's export
```

* **Class mode (default):** students paste a personal access code once per site. Calls go through the Worker.
* **Own key mode:** a student can switch to their own OpenRouter key, for example after hitting a class limit. With their access code still saved, calls go through the Worker using the student's key: the class caps and kill switch do not apply, your budget is untouched, and the calls are still logged and signed (marked `key_mode: "own"`), so grading checks work the same. The student's key is passed through for each call and never stored or logged. Without an access code, calls go straight to OpenRouter and are not verified.
* **Integrity:** each call's record (student, app, model, tokens, cost, and SHA-256 hashes of the exact prompt and response) is signed by the Worker. Editing the prompt or response text, or copying another student's calls, is detected by `verify_exports.R`.

## One time setup (instructor)

You need Node.js 18+, a Cloudflare account, and the `courseapps` R package. In R, connect with `Sys.setenv(COURSEAPPS_API = "https://your-worker-url", COURSEAPPS_ADMIN_TOKEN = "...")`. Run these from the `worker/` folder.

1. **Log in and create the database**
   ```
   npx wrangler login
   npx wrangler d1 create dmb-course
   ```
   Paste the printed `database_id` into `wrangler.toml`, then:
   ```
   npx wrangler d1 execute dmb-course --remote --file=schema.sql
   ```
   If your database was created before Dec 29, 2026, also run `--file=migrations/001_key_mode.sql`.
2. **OpenRouter key.** In OpenRouter create a key only for this course, with a credit limit (start around $300), and turn off auto top up.
3. **Signing key.** From the repo root run `node tools/make_signing_key.mjs`. Copy the PRIVATE JWK for the next step, and put the public `x` value in `tools/public_keys.json` under the key id in `wrangler.toml` (`SIGNING_KID`).
4. **Secrets** (typed into the prompt, never saved in a file):
   ```
   npx wrangler secret put OPENROUTER_API_KEY
   npx wrangler secret put SIGNING_PRIVATE_KEY
   npx wrangler secret put ADMIN_TOKEN        # a long random string, for you only
   npx wrangler secret put CODE_PEPPER        # a long random string; changing it invalidates all codes
   ```
5. **Allowed sites.** List every app domain in `ALLOWED_ORIGINS` in `wrangler.toml`.
6. **Deploy:** `npx wrangler deploy`. Optionally add a custom domain such as `api.yourdomain.com` in the Cloudflare dashboard (Worker, Settings, Domains and Routes).
7. **Check models:** in R, `library(courseapps); checkModels()`. Fix any id that shows `available = FALSE` in `worker/src/config.js` and redeploy.
8. **Codes:** for yourself, `issueSingleCode("Ted Kwartler", instructor = TRUE)`. For the class, `issueCodes(c("a@g.harvard.edu", "b@g.harvard.edu"), "~/Private/codes.csv")` or pass a roster CSV whose first column is the student emails. Rerun it any time for late registrations; existing students keep their codes. Share each code privately through Canvas.

## Limits (change any time, no redeploy)

Defaults are in `worker/src/config.js`. Change them from R with `setSettings()`:

| Setting | Default | Meaning |
|---------|---------|---------|
| `student_daily_cap_usd` | 1.00 | Per student per UTC day |
| `student_term_cap_usd` | 5.00 | Per student for the term |
| `class_daily_cap_usd` | 25.00 | Whole class per day |
| `class_term_cap_usd` | 250.00 | Whole class for the term |
| `requests_per_minute` | 20 | Per student |
| `max_tokens_cap` | 4000 | Upper limit on any one response |
| `term_end` | 2027-05-16 | Codes stop working on this date |
| `kill_switch` | 0 | `killSwitch(TRUE)` pauses all students (instructors still work) |

Per student overrides: `setStudentCaps("s123", termCap = 10)`. Model allowlists per app are in `config.js` (`APPS`), and need a redeploy.

## Making a new app

1. Create the app repo, copy `shared/dmb-kit.js`, `shared/dmb-theme.css`, `template/index.html` and `template/llms.txt` into it (llms.txt goes in `public/` next to robots.txt and sitemap.xml).
2. Replace every `{{PLACEHOLDER}}` in `index.html`: title, one sentence description, domain, app id, assignment id, and `API_BASE` (the Worker URL).
3. Add the app id and its models to `APPS` in `worker/src/config.js` if it needs anything beyond the default list, and add its domain to `ALLOWED_ORIGINS`. Redeploy the Worker.
4. Build the app in the APP AREA using `DMB.chat()`, `DMB.addArtifact()` and `DMB.exportBundle()`.
5. Write the static About (150 to 300 words) and FAQ. Keep the byline and footer.

Kit API in short:

```js
DMB.init({ appId, assignmentId, appVersion, apiBase });
const models = await DMB.models();                 // allowlist for this app, with fallback prices
const r = await DMB.chat({ model, messages, stream: true, temperature, max_tokens,
                           label: "Model A", onDelta: (piece, all) => {} });
// r.text, r.usage.{input_tokens, output_tokens, cost_usd}, r.ttft_ms, r.total_ms, r.verified
DMB.addArtifact("scores", { ... });                // anything the student produces
await DMB.exportBundle({ reflection: "..." });     // downloads the submission JSON
DMB.newSession();                                  // clear the saved session
```

## Grading

```r
library(courseapps)
res <- verifyFolder("~/Grading/llmdif", "tools/public_keys.json", "~/Grading/llmdif_check.csv")
subset(res$files, needs_review)
```

`needs_review` is TRUE when any step fails a check, the claimed totals do not match the signed totals, a signed call appears in another student's file, or the file was made in own key mode.

## Runbook

* **Rotate the OpenRouter key:** create a new key in OpenRouter, `npx wrangler secret put OPENROUTER_API_KEY`, test one call, delete the old key.
* **Suspected leak or runaway spend:** `killSwitch(TRUE)`, check `spendSummary()`, disable the key in OpenRouter, rotate it, reissue affected codes (`setCodeStatus()` or `issueCodes(..., reissue = TRUE)`), then `killSwitch(FALSE)`.
* **A student lost or shared a code:** reissue just that student by running `issueCodes()` with a one row roster and `reissue = TRUE`.
* **End of term:** export `usageData()` for your records, set every code to revoked or let `term_end` expire them, rotate the OpenRouter key.
* **Signing key:** rotate only between terms. Add the new public key to `public_keys.json` and keep the old ones.

## Privacy

The Worker stores, per call: student id, section, app, model, token counts, cost, timing, status, character counts and SHA-256 hashes of the prompt and response. It does not store prompt or response text, and never stores a student's own OpenRouter key. Student work stays in the browser until the student downloads it.
