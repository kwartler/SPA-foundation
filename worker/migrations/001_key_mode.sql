-- AI assisted with Claude
-- Only needed if the database was created from an older schema.sql (before key_mode existed):
--   npx wrangler d1 execute dmb-course --remote --file=migrations/001_key_mode.sql
ALTER TABLE usage ADD COLUMN key_mode TEXT NOT NULL DEFAULT 'class';
