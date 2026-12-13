-- Owner-approved additions (2026-12-13): member/guest choice at sign-up, and rounds that close themselves.
-- Adds only: nothing existing is changed or removed.

-- 'member' (Miles Grant member) or 'guest', chosen by the player at sign-up; NULL = not answered yet.
ALTER TABLE users ADD COLUMN player_type TEXT;

-- 'auto' when the server closed a round after 2 hours with no activity (a new score reopens it).
ALTER TABLE rounds ADD COLUMN closed_by TEXT;
