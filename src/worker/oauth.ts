import { Hono } from 'hono';
import { cors } from 'hono/cors';
import {
  authenticateRequest,
  createSessionToken,
  mintApiKey,
  setSessionCookie,
  verifyPassword,
} from './auth.js';
import type { Env } from './env.js';

function randomToken(bytes = 24): string {
  const buf = new Uint8Array(bytes);
  crypto.getRandomValues(buf);
  let bin = '';
  for (let i = 0; i < buf.length; i++) bin += String.fromCharCode(buf[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function pkceS256(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  const bytes = new Uint8Array(digest);
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function escapeHtml(str: string): string {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function renderAuthorizePage(params: {
  clientName: string;
  clientId: string;
  redirectUri: string;
  state: string;
  codeChallenge: string;
  codeChallengeMethod: string;
  scope: string;
  loggedInUsername: string | null;
  error?: string;
}): string {
  const hiddenFields = `
    <input type="hidden" name="client_id" value="${escapeHtml(params.clientId)}" />
    <input type="hidden" name="redirect_uri" value="${escapeHtml(params.redirectUri)}" />
    <input type="hidden" name="state" value="${escapeHtml(params.state)}" />
    <input type="hidden" name="code_challenge" value="${escapeHtml(params.codeChallenge)}" />
    <input type="hidden" name="code_challenge_method" value="${escapeHtml(params.codeChallengeMethod)}" />
    <input type="hidden" name="scope" value="${escapeHtml(params.scope)}" />
  `;

  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Authorize ${escapeHtml(params.clientName)} — Moon Cards</title>
  <style>
    :root { color-scheme: light dark; }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100svh;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 20px;
      font-family: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", Roboto, sans-serif;
      background: #fafafa;
      color: #171717;
    }
    @media (prefers-color-scheme: dark) {
      body { background: #0a0a0a; color: #f5f5f5; }
      .card { background: #171717 !important; border-color: #262626 !important; }
      input { background: #0a0a0a !important; border-color: #404040 !important; color: #f5f5f5 !important; }
      .muted { color: #a3a3a3 !important; }
      .btn-secondary { background: #262626 !important; color: #e5e5e5 !important; border-color: #404040 !important; }
    }
    .card {
      width: 100%;
      max-width: 400px;
      background: #fff;
      border: 1px solid #e5e5e5;
      border-radius: 16px;
      padding: 28px;
      box-shadow: 0 10px 30px -15px rgba(0,0,0,0.12);
    }
    h1 { font-size: 20px; margin: 0 0 8px; letter-spacing: -0.02em; }
    .muted { color: #737373; font-size: 14px; line-height: 1.5; margin: 0 0 20px; }
    label { display: block; font-size: 11px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.08em; color: #737373; margin-bottom: 6px; }
    input[type="text"], input[type="password"] {
      width: 100%; padding: 10px 12px; border-radius: 8px; border: 1px solid #d4d4d4;
      font-size: 15px; margin-bottom: 14px;
    }
    .error {
      background: #fef2f2; border: 1px solid #fecaca; color: #b91c1c;
      padding: 10px 12px; border-radius: 8px; font-size: 13px; margin-bottom: 16px;
    }
    .actions { display: flex; gap: 10px; margin-top: 8px; }
    button {
      flex: 1; padding: 11px 16px; border-radius: 10px; font-size: 14px; font-weight: 600;
      cursor: pointer; border: none;
    }
    .btn-primary { background: #16a34a; color: #fff; }
    .btn-primary:hover { background: #15803d; }
    .btn-secondary { background: #f5f5f5; color: #404040; border: 1px solid #e5e5e5; }
    .pill {
      display: inline-block; font-size: 12px; font-weight: 500; padding: 3px 8px;
      border-radius: 999px; background: rgba(22,163,74,0.12); color: #16a34a; margin-bottom: 12px;
    }
  </style>
</head>
<body>
  <div class="card">
    <div class="pill">Moon Cards MCP</div>
    <h1>Connect ${escapeHtml(params.clientName)}?</h1>
    <p class="muted">
      <strong>${escapeHtml(params.clientName)}</strong> is requesting permission to view, create, edit, and organize cards in your Moon Cards account.
      You can revoke access anytime in Moon Cards &rarr; Sync &amp; MCP.
    </p>
    ${params.error ? `<div class="error">${escapeHtml(params.error)}</div>` : ''}
    <form method="post" action="/oauth/authorize">
      ${hiddenFields}
      ${
        params.loggedInUsername
          ? `<p class="muted" style="margin-bottom:16px">Signed in as <strong>${escapeHtml(params.loggedInUsername)}</strong></p>`
          : `
            <label for="username">Username</label>
            <input id="username" name="username" type="text" autocomplete="username" required autofocus />
            <label for="password">Password</label>
            <input id="password" name="password" type="password" autocomplete="current-password" required />
          `
      }
      <div class="actions">
        <button type="submit" name="decision" value="deny" class="btn-secondary">Deny</button>
        <button type="submit" name="decision" value="approve" class="btn-primary">Approve</button>
      </div>
    </form>
  </div>
</body>
</html>`;
}

export function registerOAuthRoutes(app: Hono<{ Bindings: Env }>) {
  const oauthCors = cors({
    origin: '*',
    allowMethods: ['GET', 'POST', 'OPTIONS'],
    allowHeaders: ['Content-Type', 'Authorization'],
  });

  app.use('/.well-known/*', oauthCors);
  app.use('/oauth/*', oauthCors);

  // RFC 9728: OAuth Protected Resource Metadata (root and /mcp suffix)
  const protectedResourceHandler = (c: any) => {
    const origin = new URL(c.req.url).origin;
    return c.json({
      resource: `${origin}/mcp`,
      authorization_servers: [origin],
      bearer_methods_supported: ['header'],
      scopes_supported: ['cards:read', 'cards:write'],
    });
  };
  app.get('/.well-known/oauth-protected-resource', protectedResourceHandler);
  app.get('/.well-known/oauth-protected-resource/mcp', protectedResourceHandler);

  // RFC 8414: OAuth Authorization Server Metadata
  app.get('/.well-known/oauth-authorization-server', (c) => {
    const origin = new URL(c.req.url).origin;
    return c.json({
      issuer: origin,
      authorization_endpoint: `${origin}/oauth/authorize`,
      token_endpoint: `${origin}/oauth/token`,
      registration_endpoint: `${origin}/oauth/register`,
      response_types_supported: ['code'],
      grant_types_supported: ['authorization_code'],
      token_endpoint_auth_methods_supported: ['none', 'client_secret_post'],
      code_challenge_methods_supported: ['S256'],
      scopes_supported: ['cards:read', 'cards:write'],
    });
  });

  // RFC 7591: Dynamic Client Registration
  app.post('/oauth/register', async (c) => {
    const body = await c.req
      .json<{
        client_name?: string;
        redirect_uris?: string[];
        token_endpoint_auth_method?: string;
        grant_types?: string[];
        response_types?: string[];
      }>()
      .catch(() => null);

    if (!body || !Array.isArray(body.redirect_uris) || body.redirect_uris.length === 0) {
      return c.json(
        { error: 'invalid_client_metadata', error_description: 'redirect_uris is required' },
        400,
      );
    }

    const validUris: string[] = [];
    for (const uri of body.redirect_uris) {
      try {
        const parsed = new URL(uri);
        if (
          parsed.protocol === 'https:' ||
          parsed.hostname === 'localhost' ||
          parsed.hostname === '127.0.0.1'
        ) {
          validUris.push(uri);
        }
      } catch {
        // invalid
      }
    }
    if (validUris.length === 0) {
      return c.json({ error: 'invalid_redirect_uri' }, 400);
    }

    const clientId = `mc_client_${randomToken(12)}`;
    const clientName = (body.client_name || 'MCP Client').trim().slice(0, 80);
    const now = new Date().toISOString();

    await c.env.DB.prepare(
      `INSERT INTO oauth_clients (client_id, client_name, redirect_uris_json, token_endpoint_auth_method, created_at)
       VALUES (?, ?, ?, ?, ?)`,
    )
      .bind(clientId, clientName, JSON.stringify(validUris), 'none', now)
      .run();

    return c.json(
      {
        client_id: clientId,
        client_name: clientName,
        redirect_uris: validUris,
        grant_types: ['authorization_code'],
        response_types: ['code'],
        token_endpoint_auth_method: 'none',
        client_id_issued_at: Math.floor(Date.now() / 1000),
      },
      201,
    );
  });

  // GET /oauth/authorize — render approval page
  app.get('/oauth/authorize', async (c) => {
    const clientId = c.req.query('client_id') || '';
    const redirectUri = c.req.query('redirect_uri') || '';
    const responseType = c.req.query('response_type') || '';
    const state = c.req.query('state') || '';
    const codeChallenge = c.req.query('code_challenge') || '';
    const codeChallengeMethod = c.req.query('code_challenge_method') || 'S256';
    const scope = c.req.query('scope') || 'cards:read cards:write';

    if (responseType !== 'code' || !clientId || !redirectUri || !codeChallenge) {
      return c.text('Invalid OAuth authorization request (missing required parameters).', 400);
    }
    if (codeChallengeMethod !== 'S256') {
      return c.text('Only PKCE S256 is supported.', 400);
    }

    const client = await c.env.DB.prepare(
      'SELECT client_id, client_name, redirect_uris_json FROM oauth_clients WHERE client_id = ?',
    )
      .bind(clientId)
      .first<{ client_id: string; client_name: string; redirect_uris_json: string }>();

    if (!client) {
      return c.text('Unknown OAuth client_id.', 400);
    }

    const allowedUris: string[] = JSON.parse(client.redirect_uris_json);
    if (!allowedUris.includes(redirectUri)) {
      return c.text('redirect_uri does not match registered client.', 400);
    }

    const user = await authenticateRequest(c);

    return c.html(
      renderAuthorizePage({
        clientName: client.client_name,
        clientId,
        redirectUri,
        state,
        codeChallenge,
        codeChallengeMethod,
        scope,
        loggedInUsername: user?.username ?? null,
      }),
    );
  });

  // POST /oauth/authorize — process approval / login
  app.post('/oauth/authorize', async (c) => {
    const form = await c.req.parseBody();
    const clientId = String(form.client_id || '');
    const redirectUri = String(form.redirect_uri || '');
    const state = String(form.state || '');
    const codeChallenge = String(form.code_challenge || '');
    const codeChallengeMethod = String(form.code_challenge_method || 'S256');
    const scope = String(form.scope || 'cards:read cards:write');
    const decision = String(form.decision || '');

    const client = await c.env.DB.prepare(
      'SELECT client_id, client_name, redirect_uris_json FROM oauth_clients WHERE client_id = ?',
    )
      .bind(clientId)
      .first<{ client_id: string; client_name: string; redirect_uris_json: string }>();

    if (!client) return c.text('Unknown OAuth client_id.', 400);
    const allowedUris: string[] = JSON.parse(client.redirect_uris_json);
    if (!allowedUris.includes(redirectUri)) return c.text('Invalid redirect_uri.', 400);

    if (decision === 'deny') {
      const target = new URL(redirectUri);
      target.searchParams.set('error', 'access_denied');
      if (state) target.searchParams.set('state', state);
      return c.redirect(target.toString(), 302);
    }

    let userId: number | null = null;
    const sessionUser = await authenticateRequest(c);
    if (sessionUser) {
      userId = sessionUser.id;
    } else {
      const username = String(form.username || '').trim();
      const password = String(form.password || '');
      const row = await c.env.DB.prepare(
        'SELECT id, username, password_hash FROM users WHERE username = ?',
      )
        .bind(username)
        .first<{ id: number; username: string; password_hash: string }>();

      if (!row || !(await verifyPassword(password, row.password_hash))) {
        return c.html(
          renderAuthorizePage({
            clientName: client.client_name,
            clientId,
            redirectUri,
            state,
            codeChallenge,
            codeChallengeMethod,
            scope,
            loggedInUsername: null,
            error: 'Invalid username or password.',
          }),
          401,
        );
      }

      userId = row.id;
      const sessionToken = await createSessionToken(c.env, row.id);
      setSessionCookie(c, sessionToken);
    }

    const code = randomToken(32);
    const now = new Date();
    const expiresAt = new Date(now.getTime() + 10 * 60 * 1000).toISOString();

    await c.env.DB.prepare(
      `INSERT INTO oauth_codes (code, client_id, user_id, redirect_uri, code_challenge, code_challenge_method, scope, expires_at, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(
        code,
        clientId,
        userId,
        redirectUri,
        codeChallenge,
        codeChallengeMethod,
        scope,
        expiresAt,
        now.toISOString(),
      )
      .run();

    const target = new URL(redirectUri);
    target.searchParams.set('code', code);
    if (state) target.searchParams.set('state', state);
    return c.redirect(target.toString(), 302);
  });

  // POST /oauth/token — exchange authorization code + PKCE verifier for Bearer token
  app.post('/oauth/token', async (c) => {
    const contentType = c.req.header('content-type') || '';
    let grantType = '';
    let code = '';
    let redirectUri = '';
    let clientId = '';
    let codeVerifier = '';

    if (contentType.includes('application/json')) {
      const body = await c.req
        .json<Record<string, string>>()
        .catch(() => ({} as Record<string, string>));
      grantType = body.grant_type || '';
      code = body.code || '';
      redirectUri = body.redirect_uri || '';
      clientId = body.client_id || '';
      codeVerifier = body.code_verifier || '';
    } else {
      const form = await c.req.parseBody();
      grantType = String(form.grant_type || '');
      code = String(form.code || '');
      redirectUri = String(form.redirect_uri || '');
      clientId = String(form.client_id || '');
      codeVerifier = String(form.code_verifier || '');
    }

    if (grantType !== 'authorization_code') {
      return c.json({ error: 'unsupported_grant_type' }, 400);
    }
    if (!code || !codeVerifier) {
      return c.json(
        { error: 'invalid_request', error_description: 'code and code_verifier are required' },
        400,
      );
    }

    const row = await c.env.DB.prepare(
      `SELECT oc.*, c.client_name
       FROM oauth_codes oc
       JOIN oauth_clients c ON c.client_id = oc.client_id
       WHERE oc.code = ?`,
    )
      .bind(code)
      .first<{
        code: string;
        client_id: string;
        client_name: string;
        user_id: number;
        redirect_uri: string;
        code_challenge: string;
        scope: string;
        expires_at: string;
      }>();

    if (!row) {
      return c.json(
        { error: 'invalid_grant', error_description: 'Authorization code not found or already used' },
        400,
      );
    }

    // Single-use: delete immediately
    await c.env.DB.prepare('DELETE FROM oauth_codes WHERE code = ?').bind(code).run();

    if (Date.parse(row.expires_at) < Date.now()) {
      return c.json({ error: 'invalid_grant', error_description: 'Authorization code expired' }, 400);
    }
    if (clientId && clientId !== row.client_id) {
      return c.json({ error: 'invalid_grant', error_description: 'client_id mismatch' }, 400);
    }
    if (redirectUri && redirectUri !== row.redirect_uri) {
      return c.json({ error: 'invalid_grant', error_description: 'redirect_uri mismatch' }, 400);
    }

    const computedChallenge = await pkceS256(codeVerifier);
    if (computedChallenge !== row.code_challenge) {
      return c.json(
        { error: 'invalid_grant', error_description: 'PKCE code_verifier mismatch' },
        400,
      );
    }

    const minted = await mintApiKey(c.env.DB, row.user_id, `${row.client_name} (OAuth)`);

    return c.json(
      {
        access_token: minted.plaintext,
        token_type: 'Bearer',
        expires_in: 60 * 60 * 24 * 365,
        scope: row.scope,
      },
      200,
      {
        'Cache-Control': 'no-store',
        Pragma: 'no-cache',
      },
    );
  });
}
