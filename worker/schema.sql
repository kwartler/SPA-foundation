-- AI assisted with Claude
-- D1 schema for the course LLM proxy. Apply with:
--   npx wrangler d1 execute dmb-course --remote --file=schema.sql

CREATE TABLE IF NOT EXISTS students (
  student_id    TEXT PRIMARY KEY,
  name          TEXT,
  email         TEXT,
  section       TEXT,
  role          TEXT NOT NULL DEFAULT 'student',   -- student | instructor | ta
  code_hash     TEXT UNIQUE,
  status        TEXT NOT NULL DEFAULT 'active',    -- active | suspended | revoked
  expires_at    TEXT,                              -- ISO date; NULL means use settings.term_end
  daily_cap_usd REAL,                              -- NULL means use settings
  term_cap_usd  REAL,                              -- NULL means use settings
  seq           INTEGER NOT NULL DEFAULT 0,        -- per student call counter (signed)
  created_at    TEXT NOT NULL,
  last_used_at  TEXT
);

CREATE TABLE IF NOT EXISTS usage (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  request_id       TEXT NOT NULL,
  ts               TEXT NOT NULL,
  day              TEXT NOT NULL,                  -- YYYY-MM-DD (UTC) for daily caps
  student_id       TEXT NOT NULL,
  section          TEXT,
  app_id           TEXT,
  assignment_id    TEXT,
  app_version      TEXT,
  endpoint         TEXT,
  model_requested  TEXT,
  model_used       TEXT,
  input_tokens     INTEGER,
  output_tokens    INTEGER,
  total_tokens     INTEGER,
  cost_usd         REAL NOT NULL DEFAULT 0,
  cost_estimated   INTEGER NOT NULL DEFAULT 0,
  ttfb_ms          INTEGER,
  total_ms         INTEGER,
  streamed         INTEGER,
  status           TEXT,                           -- ok | upstream_error | client_abort | blocked:<reason>
  finish_reason    TEXT,
  prompt_chars     INTEGER,
  response_chars   INTEGER,
  prompt_sha256    TEXT,
  response_sha256  TEXT,
  seq              INTEGER,
  key_mode         TEXT NOT NULL DEFAULT 'class'     -- class (course key pays) | own (student's key pays)
);

CREATE INDEX IF NOT EXISTS idx_usage_student_day ON usage (student_id, day);
CREATE INDEX IF NOT EXISTS idx_usage_day ON usage (day);
CREATE INDEX IF NOT EXISTS idx_usage_ts ON usage (ts);

CREATE TABLE IF NOT EXISTS settings (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
