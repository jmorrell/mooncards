export interface SqlRunResult {
  lastRowId: number;
  changes: number;
}

export interface SqlStore {
  first<T = Record<string, unknown>>(sql: string, ...params: unknown[]): T | null;
  all<T = Record<string, unknown>>(sql: string, ...params: unknown[]): T[];
  run(sql: string, ...params: unknown[]): SqlRunResult;
  exec(sql: string): void;
}

export const SCHEMA_SQL = `
-- Moon Cards SQLite schema (lives inside the SQLite Durable Object)

CREATE TABLE IF NOT EXISTS app_config (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  card_style TEXT NOT NULL DEFAULT 'sans',
  speech_lang TEXT NOT NULL DEFAULT 'es-MX',
  created_at TEXT NOT NULL,
  last_login TEXT
);

CREATE TABLE IF NOT EXISTS api_keys (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  lookup TEXT NOT NULL UNIQUE,
  key_hash TEXT NOT NULL,
  created_at TEXT NOT NULL,
  last_used_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_api_keys_user ON api_keys(user_id);
CREATE INDEX IF NOT EXISTS idx_api_keys_lookup ON api_keys(lookup);

CREATE TABLE IF NOT EXISTS cards (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  card_uuid TEXT NOT NULL,
  front TEXT NOT NULL,
  back TEXT NOT NULL,
  context TEXT,
  fsrs_state INTEGER NOT NULL DEFAULT 0,
  stability REAL NOT NULL DEFAULT 0,
  difficulty REAL NOT NULL DEFAULT 0,
  elapsed_days INTEGER NOT NULL DEFAULT 0,
  scheduled_days INTEGER NOT NULL DEFAULT 0,
  learning_steps INTEGER NOT NULL DEFAULT 0,
  reps INTEGER NOT NULL DEFAULT 0,
  lapses INTEGER NOT NULL DEFAULT 0,
  last_reviewed TEXT,
  next_due TEXT,
  times_reviewed INTEGER NOT NULL DEFAULT 0,
  last_rating TEXT,
  flagged INTEGER NOT NULL DEFAULT 0,
  deleted_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(user_id, card_uuid)
);

CREATE INDEX IF NOT EXISTS idx_cards_user_due ON cards(user_id, deleted_at, next_due);
CREATE INDEX IF NOT EXISTS idx_cards_user_uuid ON cards(user_id, card_uuid);
CREATE INDEX IF NOT EXISTS idx_cards_user_updated ON cards(user_id, updated_at);

CREATE TABLE IF NOT EXISTS tags (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  UNIQUE(user_id, name)
);

CREATE INDEX IF NOT EXISTS idx_tags_user ON tags(user_id);

CREATE TABLE IF NOT EXISTS card_tags (
  card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
  tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (card_id, tag_id)
);

CREATE INDEX IF NOT EXISTS idx_card_tags_tag ON card_tags(tag_id);

CREATE TABLE IF NOT EXISTS reviews (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
  client_review_id TEXT UNIQUE,
  rating TEXT NOT NULL,
  mode TEXT NOT NULL DEFAULT 'flashcard',
  reviewed_at TEXT NOT NULL,
  stability REAL,
  difficulty REAL
);

CREATE INDEX IF NOT EXISTS idx_reviews_user_date ON reviews(user_id, reviewed_at);
CREATE INDEX IF NOT EXISTS idx_reviews_card ON reviews(card_id, reviewed_at);

-- OAuth 2.1 + Dynamic Client Registration tables for MCP connectors
CREATE TABLE IF NOT EXISTS oauth_clients (
  client_id TEXT PRIMARY KEY,
  client_name TEXT NOT NULL,
  redirect_uris_json TEXT NOT NULL,
  token_endpoint_auth_method TEXT NOT NULL DEFAULT 'none',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS oauth_codes (
  code TEXT PRIMARY KEY,
  client_id TEXT NOT NULL REFERENCES oauth_clients(client_id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  redirect_uri TEXT NOT NULL,
  code_challenge TEXT NOT NULL,
  code_challenge_method TEXT NOT NULL DEFAULT 'S256',
  scope TEXT NOT NULL DEFAULT 'cards:read cards:write',
  expires_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_oauth_codes_expires ON oauth_codes(expires_at);
`;

function splitStatements(sql: string): string[] {
  return sql
    .split(';')
    .map((stmt) => stmt.trim())
    .filter((stmt) => stmt.length > 0 && stmt.replace(/--.*$/gm, '').trim().length > 0);
}

export class DurableObjectSqlStore implements SqlStore {
  constructor(private readonly sql: SqlStorage) {}

  first<T = Record<string, unknown>>(sql: string, ...params: unknown[]): T | null {
    const rows = this.sql.exec(sql, ...params).toArray();
    return (rows[0] as T | undefined) ?? null;
  }

  all<T = Record<string, unknown>>(sql: string, ...params: unknown[]): T[] {
    return this.sql.exec(sql, ...params).toArray() as T[];
  }

  run(sql: string, ...params: unknown[]): SqlRunResult {
    const cursor = this.sql.exec(sql, ...params);
    const rows = cursor.toArray();
    let lastRowId = 0;
    const firstRow = rows[0] as { id?: unknown } | undefined;
    if (firstRow && typeof firstRow === 'object' && firstRow.id !== undefined) {
      lastRowId = Number(firstRow.id);
    } else {
      lastRowId = Number(
        this.sql.exec('SELECT last_insert_rowid() AS id').one().id ?? 0,
      );
    }
    let changes = cursor.rowsWritten;
    if (typeof changes !== 'number') {
      changes = Number(this.sql.exec('SELECT changes() AS ch').one().ch ?? 0);
    }
    return { lastRowId, changes };
  }

  exec(sql: string): void {
    for (const statement of splitStatements(sql)) {
      this.sql.exec(statement).toArray();
    }
  }
}

export function initSchema(store: SqlStore): void {
  store.exec('PRAGMA foreign_keys = ON');
  store.exec(SCHEMA_SQL);
}
