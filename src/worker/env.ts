export interface Env {
  DB: D1Database;
  AI: Ai;
  ASSETS?: Fetcher;
  AUTH_SECRET?: string;
  MCP_API_KEY?: string;
}

export interface AuthUser {
  id: number;
  username: string;
  card_style: 'sans' | 'serif' | 'mono';
  speech_lang: string;
  authMethod: 'session' | 'api_key' | 'env_key';
}
