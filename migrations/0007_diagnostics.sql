-- Owner-approved addition (2026-12-13: every user's frame rate, memory, heat and device diagnostics in Admin,
-- with no extra permission prompts). Adds only: nothing existing is changed or removed.
-- Rows carry the account id when signed in (deleted with the account), else nothing that identifies a person.
CREATE TABLE IF NOT EXISTS diagnostics (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  kind          TEXT NOT NULL,            -- perf | round | crash | hang | cpu | disk | launch
  user_id       TEXT,                     -- NULL for guests
  member        INTEGER NOT NULL DEFAULT 0,
  device_model  TEXT,                     -- e.g. iPhone14,3
  os_version    TEXT,
  app_version   TEXT,
  mode          TEXT,                     -- simple | pro
  text_size     TEXT,                     -- Dynamic Type category
  gfx_level     TEXT,
  hole          INTEGER,
  fps_avg       REAL,
  fps_min       REAL,
  frame_ms_p95  REAL,
  mem_mb        REAL,
  mem_peak_mb   REAL,
  thermal       INTEGER,                  -- 0 nominal, 1 fair, 2 serious, 3 critical
  low_power     INTEGER,                  -- 0/1 (round: minutes in Low Power Mode)
  gps_acc_m     REAL,                     -- average horizontal accuracy, metres
  battery_used  REAL,                     -- percent used over the round
  minutes       REAL,
  round_id      TEXT,
  detail        TEXT,                     -- crash/hang summary, max 2000 chars
  created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS diagnostics_time ON diagnostics(created_at);
CREATE INDEX IF NOT EXISTS diagnostics_user ON diagnostics(user_id, created_at);
CREATE INDEX IF NOT EXISTS diagnostics_kind ON diagnostics(kind, created_at);
