CREATE TABLE IF NOT EXISTS blobs (
  channel TEXT PRIMARY KEY,
  write_hash TEXT NOT NULL,
  data TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
