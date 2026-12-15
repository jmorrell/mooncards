///|
pub const SCHEMA_SQL : String = "-- Moon Cards SQLite schema (lives inside the SQLite Durable Object)\n\n" +
  "CREATE TABLE IF NOT EXISTS app_config (\n" +
  "  key TEXT PRIMARY KEY,\n" +
  "  value TEXT NOT NULL\n" +
  ");\n\n" +
  "CREATE TABLE IF NOT EXISTS users (\n" +
  "  id INTEGER PRIMARY KEY AUTOINCREMENT,\n" +
  "  username TEXT NOT NULL UNIQUE,\n" +
  "  password_hash TEXT NOT NULL,\n" +
  "  card_style TEXT NOT NULL DEFAULT 'sans',\n" +
  "  speech_lang TEXT NOT NULL DEFAULT 'es-MX',\n" +
  "  created_at TEXT NOT NULL,\n" +
  "  last_login TEXT\n" +
  ");\n\n" +
  "CREATE TABLE IF NOT EXISTS api_keys (\n" +
  "  id INTEGER PRIMARY KEY AUTOINCREMENT,\n" +
  "  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" +
  "  name TEXT NOT NULL,\n" +
  "  lookup TEXT NOT NULL UNIQUE,\n" +
  "  key_hash TEXT NOT NULL,\n" +
  "  created_at TEXT NOT NULL,\n" +
  "  last_used_at TEXT\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_api_keys_user ON api_keys(user_id);\n" +
  "CREATE INDEX IF NOT EXISTS idx_api_keys_lookup ON api_keys(lookup);\n\n" +
  "CREATE TABLE IF NOT EXISTS cards (\n" +
  "  id INTEGER PRIMARY KEY AUTOINCREMENT,\n" +
  "  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" +
  "  card_uuid TEXT NOT NULL,\n" +
  "  front TEXT NOT NULL,\n" +
  "  back TEXT NOT NULL,\n" +
  "  context TEXT,\n" +
  "  fsrs_state INTEGER NOT NULL DEFAULT 0,\n" +
  "  stability REAL NOT NULL DEFAULT 0,\n" +
  "  difficulty REAL NOT NULL DEFAULT 0,\n" +
  "  elapsed_days INTEGER NOT NULL DEFAULT 0,\n" +
  "  scheduled_days INTEGER NOT NULL DEFAULT 0,\n" +
  "  learning_steps INTEGER NOT NULL DEFAULT 0,\n" +
  "  reps INTEGER NOT NULL DEFAULT 0,\n" +
  "  lapses INTEGER NOT NULL DEFAULT 0,\n" +
  "  last_reviewed TEXT,\n" +
  "  next_due TEXT,\n" +
  "  times_reviewed INTEGER NOT NULL DEFAULT 0,\n" +
  "  last_rating TEXT,\n" +
  "  flagged INTEGER NOT NULL DEFAULT 0,\n" +
  "  deleted_at TEXT,\n" +
  "  created_at TEXT NOT NULL,\n" +
  "  updated_at TEXT NOT NULL,\n" +
  "  UNIQUE(user_id, card_uuid)\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_cards_user_due ON cards(user_id, deleted_at, next_due);\n" +
  "CREATE INDEX IF NOT EXISTS idx_cards_user_uuid ON cards(user_id, card_uuid);\n" +
  "CREATE INDEX IF NOT EXISTS idx_cards_user_updated ON cards(user_id, updated_at);\n\n" +
  "CREATE TABLE IF NOT EXISTS tags (\n" +
  "  id INTEGER PRIMARY KEY AUTOINCREMENT,\n" +
  "  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" +
  "  name TEXT NOT NULL,\n" +
  "  UNIQUE(user_id, name)\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_tags_user ON tags(user_id);\n\n" +
  "CREATE TABLE IF NOT EXISTS card_tags (\n" +
  "  card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,\n" +
  "  tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,\n" +
  "  PRIMARY KEY (card_id, tag_id)\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_card_tags_tag ON card_tags(tag_id);\n\n" +
  "CREATE TABLE IF NOT EXISTS reviews (\n" +
  "  id INTEGER PRIMARY KEY AUTOINCREMENT,\n" +
  "  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" +
  "  card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,\n" +
  "  client_review_id TEXT UNIQUE,\n" +
  "  rating TEXT NOT NULL,\n" +
  "  mode TEXT NOT NULL DEFAULT 'flashcard',\n" +
  "  reviewed_at TEXT NOT NULL,\n" +
  "  stability REAL,\n" +
  "  difficulty REAL\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_reviews_user_date ON reviews(user_id, reviewed_at);\n" +
  "CREATE INDEX IF NOT EXISTS idx_reviews_card ON reviews(card_id, reviewed_at);\n\n" +
  "-- OAuth 2.1 + Dynamic Client Registration tables for MCP connectors\n" +
  "CREATE TABLE IF NOT EXISTS oauth_clients (\n" +
  "  client_id TEXT PRIMARY KEY,\n" +
  "  client_name TEXT NOT NULL,\n" +
  "  redirect_uris_json TEXT NOT NULL,\n" +
  "  token_endpoint_auth_method TEXT NOT NULL DEFAULT 'none',\n" +
  "  created_at TEXT NOT NULL\n" +
  ");\n\n" +
  "CREATE TABLE IF NOT EXISTS oauth_codes (\n" +
  "  code TEXT PRIMARY KEY,\n" +
  "  client_id TEXT NOT NULL REFERENCES oauth_clients(client_id) ON DELETE CASCADE,\n" +
  "  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" +
  "  redirect_uri TEXT NOT NULL,\n" +
  "  code_challenge TEXT NOT NULL,\n" +
  "  code_challenge_method TEXT NOT NULL DEFAULT 'S256',\n" +
  "  scope TEXT NOT NULL DEFAULT 'cards:read cards:write',\n" +
  "  expires_at TEXT NOT NULL,\n" +
  "  created_at TEXT NOT NULL\n" +
  ");\n\n" +
  "CREATE INDEX IF NOT EXISTS idx_oauth_codes_expires ON oauth_codes(expires_at);\n"

///|
pub fn init_schema(sql : @worker_runtime.SqlHandle) -> Unit {
  @worker_runtime.sql_exec(sql, "PRAGMA foreign_keys = ON")
  @worker_runtime.sql_exec(sql, SCHEMA_SQL)
}
