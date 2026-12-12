-- Owner-approved additions (2026-12-12). Adds only: nothing existing is changed or removed.

-- Putts and GPS shots per hole (shots = JSON array of {from:{lat,lng}, to:{lat,lng}, yards, club?}).
ALTER TABLE scores ADD COLUMN putts INTEGER;
ALTER TABLE scores ADD COLUMN shots TEXT;

-- Email + password sign-in ("pbkdf2$<iterations>$<salt b64url>$<hash b64url>"), and how the account signs in.
ALTER TABLE users ADD COLUMN password_hash TEXT;
ALTER TABLE users ADD COLUMN settings TEXT;

-- Six-digit password reset codes (stored hashed), valid 15 minutes.
CREATE TABLE IF NOT EXISTS password_resets (
  email       TEXT PRIMARY KEY,
  code_hash   TEXT NOT NULL,
  expires_at  TEXT NOT NULL,
  attempts    INTEGER NOT NULL DEFAULT 0
);

-- Anonymous guest play counts: a random per-install id, never a name, email or location.
CREATE TABLE IF NOT EXISTS guest_events (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  device_id   TEXT NOT NULL,
  event       TEXT NOT NULL CHECK (event IN ('round_start','hole','round_end')),
  hole        INTEGER,
  app_version TEXT,
  os_version  TEXT,
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS guest_events_time ON guest_events(created_at);
CREATE INDEX IF NOT EXISTS guest_events_device ON guest_events(device_id);

-- "Request new pin" from players on the green. Two agreeing requests (within ~1 yd) set the pin.
CREATE TABLE IF NOT EXISTS pin_requests (
  id          TEXT PRIMARY KEY,
  hole        INTEGER NOT NULL CHECK (hole BETWEEN 1 AND 18),
  lat         REAL NOT NULL,
  lng         REAL NOT NULL,
  accuracy_m  REAL,
  requester   TEXT NOT NULL,
  status      TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','applied','rejected')),
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS pin_requests_hole ON pin_requests(hole, status, created_at);

-- "Contact the creator" messages (the creator's address is never shown in the app).
CREATE TABLE IF NOT EXISTS contact_messages (
  id          TEXT PRIMARY KEY,
  user_id     TEXT,
  name        TEXT,
  reply_to    TEXT,
  message     TEXT NOT NULL,
  read_at     TEXT,
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

-- Push devices: playing = on the course in a round (weather alerts go only to them), plus versions for admin stats.
ALTER TABLE push_devices ADD COLUMN playing_until TEXT;
ALTER TABLE push_devices ADD COLUMN app_version TEXT;
ALTER TABLE push_devices ADD COLUMN os_version TEXT;

-- How each account signed in last (google / apple / password), for the admin split.
ALTER TABLE sessions ADD COLUMN method TEXT;
