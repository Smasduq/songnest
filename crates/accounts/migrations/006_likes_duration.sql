-- Add duration (seconds) to synced likes so the liked-songs list can show
-- track length without re-resolving every song from the catalog.
ALTER TABLE likes ADD COLUMN duration INTEGER NOT NULL DEFAULT 0;
