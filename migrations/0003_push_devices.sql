-- iPhones that want lightning alerts by push (APNs), signed in or not. The token is the APNs device token
-- (hex). env says which APNs server it belongs to: 'sandbox' (Xcode/debug builds) or 'production'
-- (TestFlight/App Store). last_event is the push_state lightning seq this device was last sent, so a
-- cron run that can't reach everyone finishes the rest on the next run.
CREATE TABLE IF NOT EXISTS push_devices (
  token           TEXT PRIMARY KEY,
  platform        TEXT NOT NULL DEFAULT 'ios',
  env             TEXT NOT NULL CHECK (env IN ('sandbox','production')),
  user_id         TEXT REFERENCES users(id) ON DELETE SET NULL,
  alerts_enabled  INTEGER NOT NULL DEFAULT 1,
  last_event      INTEGER,
  created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  last_seen       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS push_devices_user ON push_devices(user_id);

-- Small key/value rows for the cron job: 'lightning' (the last alert state and event, JSON) and
-- 'apns_jwt' (the APNs provider token, reused for 50 minutes as Apple asks).
CREATE TABLE IF NOT EXISTS push_state (
  key         TEXT PRIMARY KEY,
  value       TEXT NOT NULL,
  updated_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
