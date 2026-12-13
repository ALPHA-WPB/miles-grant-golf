-- Owner-approved additions (2026-12-13: "build that usage map", "as much information as we're able to get").
-- Adds only: nothing existing is changed or removed. No names, emails or device ids are stored in either table.

-- Anonymous on-course GPS points sent during rounds, shown only combined as a heat map. Rounded to ~1 m.
CREATE TABLE IF NOT EXISTS usage_points (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  hole        INTEGER,
  lat         REAL NOT NULL,
  lng         REAL NOT NULL,
  member      INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS usage_points_time ON usage_points(created_at);
CREATE INDEX IF NOT EXISTS usage_points_hole ON usage_points(hole, created_at);

-- Anonymous feature use counts (which screens and buttons get used).
CREATE TABLE IF NOT EXISTS usage_events (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  name        TEXT NOT NULL,
  hole        INTEGER,
  member      INTEGER NOT NULL DEFAULT 0,
  app_version TEXT,
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS usage_events_time ON usage_events(created_at);

-- When each member last opened the app (for the admin members list).
ALTER TABLE users ADD COLUMN last_seen_at TEXT;
