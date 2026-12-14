import { Hono } from 'hono';
import { runCardChat } from './chat.js';
import {
  authenticateRequest,
  clearSessionCookie,
  createSessionToken,
  hashPassword,
  mintApiKey,
  setSessionCookie,
  verifyPassword,
} from './auth.js';
import {
  applyReviewToDb,
  bulkCreateCards,
  createCard,
  createInputFromValidated,
  deleteCard,
  getAllActiveCards,
  getCardByUuid,
  getStudyStats,
  listApiKeys,
  listCards,
  processSync,
  selectDueCards,
  updateCard,
  updatePatchFromValidated,
} from './db.js';
import {
  computeTagSummaries,
  starterDeck,
  workerFormatMarkdown,
  workerParseCardCreate,
  workerParseCardPatch,
  workerParseChatRequest,
  workerParseSyncRequest,
  workerValidateAuth,
  workerValidatePasswordChange,
  workerValidateProfilePatch,
  type CardStyle,
  type SyncRequest,
} from '../shared/core.js';
import type { AuthUser, Env } from './env.js';

type AppVariables = {
  user: AuthUser;
};

function errorMessage(err: unknown, fallback: string): string {
  return err instanceof Error ? err.message : fallback;
}

export function createApiRouter() {
  const api = new Hono<{ Bindings: Env; Variables: AppVariables }>();

  // --- Auth endpoints (public) ---

  api.get('/auth/status', async (c) => {
    const countRow = await c.env.DB.prepare('SELECT COUNT(*) as cnt FROM users').first<{
      cnt: number;
    }>();
    const initialized = (countRow?.cnt ?? 0) > 0;
    const user = initialized ? await authenticateRequest(c) : null;
    return c.json({
      initialized,
      authenticated: Boolean(user),
      user: user
        ? {
            username: user.username,
            card_style: user.card_style,
            speech_lang: user.speech_lang,
          }
        : null,
    });
  });

  api.post('/auth/setup', async (c) => {
    const countRow = await c.env.DB.prepare('SELECT COUNT(*) as cnt FROM users').first<{
      cnt: number;
    }>();
    if ((countRow?.cnt ?? 0) > 0) {
      return c.json({ error: 'Account already initialized. Please log in.' }, 403);
    }

    const body = await c.req
      .json<{ username?: string; password?: string }>()
      .catch(() => null);
    let credentials;
    try {
      credentials = workerValidateAuth(
        body?.username ?? '',
        body?.password ?? '',
        true,
      );
    } catch (err) {
      return c.json({ error: errorMessage(err, 'Invalid account details.') }, 400);
    }

    const passwordHash = await hashPassword(credentials.password);
    const now = new Date().toISOString();
    const res = await c.env.DB.prepare(
      `INSERT INTO users (username, password_hash, card_style, speech_lang, created_at, last_login)
       VALUES (?, ?, 'sans', 'es-MX', ?, ?)`,
    )
      .bind(credentials.username, passwordHash, now, now)
      .run();

    const userId = Number(res.meta.last_row_id);
    const token = await createSessionToken(c.env, userId);
    setSessionCookie(c, token);

    return c.json(
      {
        ok: true,
        user: { username: credentials.username, card_style: 'sans', speech_lang: 'es-MX' },
      },
      201,
    );
  });

  api.post('/auth/login', async (c) => {
    const body = await c.req
      .json<{ username?: string; password?: string }>()
      .catch(() => null);
    let credentials;
    try {
      credentials = workerValidateAuth(
        body?.username ?? '',
        body?.password ?? '',
        false,
      );
    } catch (err) {
      return c.json({ error: errorMessage(err, 'Invalid username or password.') }, 400);
    }

    const row = await c.env.DB.prepare(
      'SELECT id, username, password_hash, card_style, speech_lang FROM users WHERE username = ?',
    )
      .bind(credentials.username)
      .first<{
        id: number;
        username: string;
        password_hash: string;
        card_style: CardStyle;
        speech_lang: string;
      }>();

    if (!row || !(await verifyPassword(credentials.password, row.password_hash))) {
      return c.json({ error: 'Invalid username or password.' }, 401);
    }

    await c.env.DB.prepare('UPDATE users SET last_login = ? WHERE id = ?')
      .bind(new Date().toISOString(), row.id)
      .run();

    const token = await createSessionToken(c.env, row.id);
    setSessionCookie(c, token);

    return c.json({
      ok: true,
      user: {
        username: row.username,
        card_style: row.card_style,
        speech_lang: row.speech_lang,
      },
    });
  });

  api.post('/auth/logout', (c) => {
    clearSessionCookie(c);
    return c.json({ ok: true });
  });

  // --- Authenticated middleware for everything else under /api ---

  api.use('*', async (c, next) => {
    const user = await authenticateRequest(c);
    if (!user) {
      return c.json({ error: 'Unauthorized' }, 401);
    }
    c.set('user', user);
    await next();
  });

  api.post('/chat', async (c) => {
    c.header('Cache-Control', 'no-store');
    const body = await c.req.json().catch(() => null);
    let request;
    try {
      request = workerParseChatRequest(body);
    } catch (err) {
      return c.json({ error: errorMessage(err, 'Send a valid card and a user message.') }, 400);
    }
    try {
      return c.json(await runCardChat(c.env, c.get('user').id, request));
    } catch {
      return c.json({ error: 'AI is unavailable right now. Please try again.' }, 502);
    }
  });

  // --- Profile & API keys ---

  api.patch('/profile', async (c) => {
    const user = c.get('user');
    const body = await c.req
      .json<{ card_style?: CardStyle; speech_lang?: string }>()
      .catch(() => null);
    if (!body) return c.json({ error: 'Invalid JSON' }, 400);

    const profile = workerValidateProfilePatch({
      card_style: body.card_style ?? null,
      speech_lang: body.speech_lang ?? null,
      current_style: user.card_style,
      current_lang: user.speech_lang,
    });

    await c.env.DB.prepare('UPDATE users SET card_style = ?, speech_lang = ? WHERE id = ?')
      .bind(profile.card_style, profile.speech_lang, user.id)
      .run();

    return c.json({
      user: {
        username: user.username,
        card_style: profile.card_style,
        speech_lang: profile.speech_lang,
      },
    });
  });

  api.post('/auth/password', async (c) => {
    const user = c.get('user');
    const body = await c.req
      .json<{ current_password?: string; new_password?: string }>()
      .catch(() => null);
    try {
      workerValidatePasswordChange(body?.current_password ?? '', body?.new_password ?? '');
    } catch (err) {
      return c.json({ error: errorMessage(err, 'New password must be at least 6 characters.') }, 400);
    }

    const row = await c.env.DB.prepare('SELECT password_hash FROM users WHERE id = ?')
      .bind(user.id)
      .first<{ password_hash: string }>();
    if (!row || !(await verifyPassword(body?.current_password ?? '', row.password_hash))) {
      return c.json({ error: 'Current password is incorrect.' }, 401);
    }

    const newHash = await hashPassword(body?.new_password ?? '');
    await c.env.DB.prepare('UPDATE users SET password_hash = ? WHERE id = ?')
      .bind(newHash, user.id)
      .run();
    return c.json({ ok: true });
  });

  api.get('/keys', async (c) => {
    const user = c.get('user');
    const keys = await listApiKeys(c.env.DB, user.id);
    return c.json({ keys });
  });

  api.post('/keys', async (c) => {
    const user = c.get('user');
    const body = await c.req
      .json<{ name?: string }>()
      .catch(() => ({ name: 'MCP Agent' }));
    const name = (body?.name || 'MCP Agent').trim().slice(0, 80);
    const minted = await mintApiKey(c.env.DB, user.id, name);
    return c.json(
      {
        api_key: minted.plaintext,
        key: {
          id: minted.id,
          name,
          lookup: minted.lookup,
          created_at: minted.created_at,
          last_used_at: null,
        },
      },
      201,
    );
  });

  api.delete('/keys/:id', async (c) => {
    const user = c.get('user');
    const id = Number(c.req.param('id'));
    if (!Number.isFinite(id)) return c.json({ error: 'Invalid key id' }, 400);
    await c.env.DB.prepare('DELETE FROM api_keys WHERE id = ? AND user_id = ?')
      .bind(id, user.id)
      .run();
    return c.json({ ok: true });
  });

  // --- Offline Sync (PWA airplane mode!) ---

  api.get('/sync', async (c) => {
    const user = c.get('user');
    const result = await processSync(
      c.env.DB,
      user.id,
      {
        username: user.username,
        card_style: user.card_style,
        speech_lang: user.speech_lang,
      },
      { reviews: [], mutations: [] },
    );
    return c.json(result);
  });

  api.post('/sync', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);
    let payload: SyncRequest;
    try {
      payload = workerParseSyncRequest(body);
    } catch (err) {
      return c.json({ error: errorMessage(err, 'Invalid sync payload or card context.') }, 400);
    }
    const result = await processSync(
      c.env.DB,
      user.id,
      {
        username: user.username,
        card_style: user.card_style,
        speech_lang: user.speech_lang,
      },
      payload,
    );
    return c.json(result);
  });

  api.get('/stats', async (c) => {
    const user = c.get('user');
    const stats = await getStudyStats(c.env.DB, user.id);
    return c.json(stats);
  });

  api.post('/starter-deck', async (c) => {
    const user = c.get('user');
    const result = await bulkCreateCards(c.env.DB, user.id, starterDeck(), {
      skipDuplicates: true,
    });
    return c.json({
      created_count: result.created.length,
      skipped_count: result.skipped,
    });
  });

  // --- Moon Cards v1-compatible REST API ---

  api.get('/v1/cards.json', async (c) => {
    const user = c.get('user');
    const search = c.req.query('search') || undefined;
    const tagsParam = c.req.query('tags');
    const tags = tagsParam ? tagsParam.split(',').filter(Boolean) : undefined;
    const flaggedParam = c.req.query('flagged');
    const flagged =
      flaggedParam === 'true' || flaggedParam === '1'
        ? true
        : flaggedParam === 'false' || flaggedParam === '0'
          ? false
          : undefined;
    const page = Number(c.req.query('page') || '1') || 1;
    const perPage = Number(c.req.query('per_page') || '50') || 50;

    const res = await listCards(c.env.DB, user.id, { search, tags, flagged, page, perPage });
    return c.json(res);
  });

  api.post('/v1/cards.json', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);
    let parsed;
    try {
      parsed = workerParseCardCreate(body);
    } catch (err) {
      return c.json(
        { error: errorMessage(err, 'Invalid card. Both front and back are required.') },
        400,
      );
    }
    const card = await createCard(c.env.DB, user.id, createInputFromValidated(parsed));
    return c.json({ card }, 201);
  });

  api.get('/v1/cards/:uuidWithExt', async (c) => {
    const user = c.get('user');
    const param = c.req.param('uuidWithExt');
    const isMd = param.endsWith('.md');
    const uuid = param.replace(/\.(json|md)$/, '');
    const found = await getCardByUuid(c.env.DB, user.id, uuid);
    if (!found) return c.json({ error: 'Card not found' }, 404);

    if (isMd) {
      const md = workerFormatMarkdown(found.card);
      return c.text(md, 200, { 'Content-Type': 'text/markdown; charset=utf-8' });
    }
    return c.json({ card: found.card });
  });

  api.on('PATCH', ['/v1/cards.json', '/v1/cards/:uuidWithExt'], async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);
    let parsed;
    try {
      parsed = workerParseCardPatch(body);
    } catch (err) {
      return c.json({ error: errorMessage(err, 'Invalid card update.') }, 400);
    }
    const uuid = c.req.param('uuidWithExt')?.replace(/\.json$/, '') || parsed.uuid;
    if (!uuid) return c.json({ error: 'Card UUID is required.' }, 400);

    const updated = await updateCard(
      c.env.DB,
      user.id,
      uuid,
      updatePatchFromValidated(parsed),
    );
    if (!updated) return c.json({ error: 'Card not found' }, 404);
    return c.json({ card: updated });
  });

  api.delete('/v1/cards/:uuidWithExt', async (c) => {
    const user = c.get('user');
    const uuid = c.req.param('uuidWithExt').replace(/\.json$/, '');
    const ok = await deleteCard(c.env.DB, user.id, uuid);
    if (!ok) return c.json({ error: 'Card not found' }, 404);
    return c.json({ ok: true });
  });

  api.get('/v1/tags.json', async (c) => {
    const user = c.get('user');
    const cards = await getAllActiveCards(c.env.DB, user.id);
    const summaries = computeTagSummaries(cards, Date.now());
    return c.json({
      tags: summaries.map((t) => t.name),
      summaries,
    });
  });

  api.get('/v1/review/due.json', async (c) => {
    const user = c.get('user');
    const limit = Number(c.req.query('limit') || '20') || 20;
    const tagsParam = c.req.query('tags');
    const tags = tagsParam ? tagsParam.split(',').filter(Boolean) : undefined;
    const includeNew =
      c.req.query('include_new') !== '0' && c.req.query('include_new') !== 'false';

    const res = await selectDueCards(c.env.DB, user.id, { limit, tags, includeNew });
    return c.json(res);
  });

  api.post('/v1/review/:uuidWithExt', async (c) => {
    const user = c.get('user');
    const uuid = c.req.param('uuidWithExt').replace(/\.json$/, '');
    const body = await c.req
      .json<{
        rating?: string;
        reviewed_at?: string;
        mode?: 'flashcard' | 'choice';
        client_review_id?: string;
      }>()
      .catch(() => null);
    if (!body?.rating) {
      return c.json({ error: 'rating is required (Again, Hard, Good, Easy)' }, 400);
    }

    const outcome = await applyReviewToDb(c.env.DB, user.id, uuid, body.rating, {
      reviewedAt: body.reviewed_at,
      mode: body.mode,
      clientReviewId: body.client_review_id,
    });
    if (outcome.status === 'invalid_rating') return c.json({ error: 'Invalid rating' }, 400);
    if (outcome.status === 'not_found') return c.json({ error: 'Card not found' }, 404);
    if (outcome.status === 'stale') {
      return c.json({ error: 'Stale review timestamp', card: outcome.card }, 409);
    }

    return c.json({ status: outcome.status, card: outcome.card });
  });

  return api;
}
