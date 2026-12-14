import type { Context } from 'hono';
import { getCookie, setCookie, deleteCookie } from 'hono/cookie';
import {
  workerExtractBearer,
  workerParseApiKeyLookup,
  workerParsePbkdf2,
  workerValidateSessionPayload,
} from '../shared/core.js';
import type { AuthUser, Env } from './env.js';

const SESSION_COOKIE = 'mooncards_session';
const SESSION_TTL_SECONDS = 60 * 60 * 24 * 90; // 90 days
const PBKDF2_ITERATIONS = 100_000;

const encoder = new TextEncoder();

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function fromHex(hex: string): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(new ArrayBuffer(hex.length / 2));
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === 'string' ? encoder.encode(input) : input;
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64UrlDecode(str: string): Uint8Array {
  const padded = str.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((str.length + 3) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

function randomHex(byteLength: number): string {
  const buf = new Uint8Array(byteLength);
  crypto.getRandomValues(buf);
  return toHex(buf);
}

export async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(value));
  return toHex(new Uint8Array(digest));
}

export async function hashPassword(password: string): Promise<string> {
  const salt = new Uint8Array(16);
  crypto.getRandomValues(salt);
  const key = await crypto.subtle.importKey('raw', encoder.encode(password), 'PBKDF2', false, [
    'deriveBits',
  ]);
  const derived = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt, iterations: PBKDF2_ITERATIONS },
    key,
    256,
  );
  return `pbkdf2$${PBKDF2_ITERATIONS}$${toHex(salt)}$${toHex(new Uint8Array(derived))}`;
}

export async function verifyPassword(password: string, storedHash: string): Promise<boolean> {
  const parsed = workerParsePbkdf2(storedHash);
  if (!parsed) return false;
  const salt = fromHex(parsed.salt_hex);
  const expected = fromHex(parsed.hash_hex);
  if (expected.length === 0) return false;
  const key = await crypto.subtle.importKey('raw', encoder.encode(password), 'PBKDF2', false, [
    'deriveBits',
  ]);
  const derived = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt, iterations: parsed.iterations },
    key,
    256,
  );
  return timingSafeEqual(new Uint8Array(derived), expected);
}

async function getSigningSecret(env: Env): Promise<string> {
  if (env.AUTH_SECRET && env.AUTH_SECRET.length >= 16) {
    return env.AUTH_SECRET;
  }
  const existing = await env.DB.prepare('SELECT value FROM app_config WHERE key = ?')
    .bind('cookie_secret')
    .first<{ value: string }>();
  if (existing?.value) {
    return existing.value;
  }
  const generated = randomHex(32);
  await env.DB.prepare('INSERT OR IGNORE INTO app_config (key, value) VALUES (?, ?)')
    .bind('cookie_secret', generated)
    .run();
  const row = await env.DB.prepare('SELECT value FROM app_config WHERE key = ?')
    .bind('cookie_secret')
    .first<{ value: string }>();
  return row?.value || generated;
}

async function hmacSign(secret: string, data: string): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, encoder.encode(data));
  return new Uint8Array(sig);
}

export async function createSessionToken(env: Env, userId: number): Promise<string> {
  const secret = await getSigningSecret(env);
  const payload = JSON.stringify({
    uid: userId,
    exp: Math.floor(Date.now() / 1000) + SESSION_TTL_SECONDS,
  });
  const encoded = base64UrlEncode(payload);
  const sig = await hmacSign(secret, encoded);
  return `${encoded}.${base64UrlEncode(sig)}`;
}

export async function verifySessionToken(env: Env, token: string): Promise<number | null> {
  const dot = token.indexOf('.');
  if (dot <= 0) return null;
  const encoded = token.slice(0, dot);
  const sigStr = token.slice(dot + 1);
  if (!encoded || !sigStr) return null;

  try {
    const secret = await getSigningSecret(env);
    const expectedSig = await hmacSign(secret, encoded);
    const providedSig = base64UrlDecode(sigStr);
    if (!timingSafeEqual(expectedSig, providedSig)) return null;

    const payloadBytes = base64UrlDecode(encoded);
    const payloadJson = new TextDecoder().decode(payloadBytes);
    return workerValidateSessionPayload(payloadJson, Math.floor(Date.now() / 1000));
  } catch {
    return null;
  }
}

export function setSessionCookie(c: Context<any>, token: string): void {
  const isHttps = new URL(c.req.url).protocol === 'https:';
  setCookie(c, SESSION_COOKIE, token, {
    httpOnly: true,
    secure: isHttps,
    sameSite: 'Lax',
    path: '/',
    maxAge: SESSION_TTL_SECONDS,
  });
}

export function clearSessionCookie(c: Context<any>): void {
  deleteCookie(c, SESSION_COOKIE, { path: '/' });
}

export async function mintApiKey(
  db: D1Database,
  userId: number,
  name: string,
): Promise<{ plaintext: string; id: number; lookup: string; created_at: string }> {
  const lookup = randomHex(8);
  const secret = randomHex(24);
  const plaintext = `mc_${lookup}_${secret}`;
  const keyHash = await sha256Hex(plaintext);
  const now = new Date().toISOString();

  const res = await db
    .prepare(
      'INSERT INTO api_keys (user_id, name, lookup, key_hash, created_at) VALUES (?, ?, ?, ?, ?)',
    )
    .bind(userId, name.trim() || 'API Key', lookup, keyHash, now)
    .run();

  return {
    plaintext,
    id: Number(res.meta.last_row_id),
    lookup,
    created_at: now,
  };
}

interface UserRow {
  id: number;
  username: string;
  card_style: 'sans' | 'serif' | 'mono';
  speech_lang: string;
}

async function fetchUserById(db: D1Database, id: number): Promise<UserRow | null> {
  return db
    .prepare('SELECT id, username, card_style, speech_lang FROM users WHERE id = ?')
    .bind(id)
    .first<UserRow>();
}

async function fetchPrimaryUser(db: D1Database): Promise<UserRow | null> {
  return db
    .prepare('SELECT id, username, card_style, speech_lang FROM users ORDER BY id ASC LIMIT 1')
    .first<UserRow>();
}

export async function authenticateRequest(c: Context<any>): Promise<AuthUser | null> {
  const env = c.env as Env;
  // 1. Check Bearer / X-API-Key / ?token=
  const token = workerExtractBearer(
    c.req.header('authorization') || c.req.header('Authorization') || null,
    c.req.header('x-api-key') || c.req.header('X-API-Key') || null,
    c.req.query('token') || c.req.query('api_key') || null,
  );
  if (token) {
    // Static Worker secret fallback (MCP_API_KEY)
    if (env.MCP_API_KEY && env.MCP_API_KEY.length >= 8) {
      const a = encoder.encode(token);
      const b = encoder.encode(env.MCP_API_KEY);
      if (timingSafeEqual(a, b)) {
        const owner = await fetchPrimaryUser(env.DB);
        if (owner) {
          return { ...owner, authMethod: 'env_key' };
        }
      }
    }

    // DB-stored mc_<lookup>_<secret> key (also supports legacy cc_/rc_)
    const lookup = workerParseApiKeyLookup(token);
    if (lookup) {
      const row = await env.DB.prepare(
        'SELECT id, user_id, key_hash FROM api_keys WHERE lookup = ?',
      )
        .bind(lookup)
        .first<{ id: number; user_id: number; key_hash: string }>();

      if (row) {
        const providedHash = await sha256Hex(token);
        if (timingSafeEqual(encoder.encode(providedHash), encoder.encode(row.key_hash))) {
          const user = await fetchUserById(env.DB, row.user_id);
          if (user) {
            await env.DB.prepare('UPDATE api_keys SET last_used_at = ? WHERE id = ?')
              .bind(new Date().toISOString(), row.id)
              .run();
            return { ...user, authMethod: 'api_key' };
          }
        }
      }
    }
    return null;
  }

  // 2. Check session cookie
  const sessionCookie = getCookie(c, SESSION_COOKIE);
  if (sessionCookie) {
    const userId = await verifySessionToken(env, sessionCookie);
    if (userId) {
      const user = await fetchUserById(env.DB, userId);
      if (user) {
        return { ...user, authMethod: 'session' };
      }
    }
  }

  return null;
}
