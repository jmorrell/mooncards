import { readFileSync } from 'node:fs';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { Miniflare } from 'miniflare';
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { runCardChat } from '../src/worker/chat.js';
import { createCard, getAllActiveCards, getCardByUuid } from '../src/worker/db.js';
import type { AuthUser, Env } from '../src/worker/env.js';
import { createApp } from '../src/worker/index.js';
import { createMcpServer } from '../src/worker/mcp.js';
import type { ChatRequest, SyncResponse } from '../src/shared/core.js';

const run = vi.fn<(model: string, input: Record<string, unknown>) => Promise<unknown>>();
const websearch = vi.fn<
  (options: { gatewayId: string; query: string; limit: number }) => Promise<unknown>
>();

describe('Moon Cards Worker + D1 integration', () => {
  const mf = new Miniflare({
    workers: [
      {
        config: {
          name: 'test',
          compatibilityDate: '2025-03-10',
          manifest: {
            mainModule: 'test.js',
            modules: { 'test.js': { type: 'esm', contents: 'export default {}' } },
          },
          env: { DB: { type: 'd1', id: 'test' } },
        },
      },
    ],
  });

  let db: D1Database;
  let env: Env;
  const app = createApp();

  beforeAll(async () => {
    db = await mf.getD1Database('DB');
    env = {
      DB: db,
      AI: { run, websearch } as unknown as Ai,
      MCP_API_KEY: 'test-only',
    };
    const sql = readFileSync('migrations/0001_init.sql', 'utf8');
    for (const stmt of sql.split(';').filter((s) => s.trim())) {
      await db.prepare(stmt).run();
    }
  }, 20000);

  beforeEach(async () => {
    run.mockReset();
    websearch.mockReset();
    for (const table of [
      'card_tags',
      'tags',
      'reviews',
      'cards',
      'api_keys',
      'oauth_codes',
      'oauth_clients',
      'users',
    ]) {
      await db.prepare(`DELETE FROM ${table}`).run();
    }
  });

  afterAll(() => mf.dispose());

  async function request(
    path: string,
    opts: { method?: string; body?: unknown; headers?: Record<string, string> } = {},
  ) {
    const headers: Record<string, string> = { ...(opts.headers ?? {}) };
    const init: RequestInit = { method: opts.method ?? 'GET', headers };
    if (opts.body !== undefined) {
      headers['Content-Type'] = 'application/json';
      init.body = typeof opts.body === 'string' ? opts.body : JSON.stringify(opts.body);
    }
    return app.request(path, init, env);
  }

  async function setupAccount(username = 'alice', password = 'secret1') {
    const res = await request('/api/auth/setup', {
      method: 'POST',
      body: { username, password },
    });
    expect(res.status).toBe(201);
    const setCookie = res.headers.get('set-cookie');
    expect(setCookie).toContain('mooncards_session=');
    return setCookie!.split(';')[0];
  }

  async function seedTwoUsers() {
    await db
      .prepare(
        `INSERT INTO users (username, password_hash, created_at)
         VALUES ('one', 'unused', '2026'), ('two', 'unused', '2026')`,
      )
      .run();
    const { results } = await db
      .prepare('SELECT id, username FROM users ORDER BY id ASC')
      .all<{ id: number; username: string }>();
    const one = results.find((row) => row.username === 'one')!;
    const two = results.find((row) => row.username === 'two')!;
    return { oneId: one.id, twoId: two.id };
  }

  it('supports health, auth setup/login, session cookies, API keys, and Bearer auth', async () => {
    const health = await request('/health');
    expect(health.status).toBe(200);
    const healthBody = (await health.json()) as { ok: boolean; service: string; time: string };
    expect(healthBody).toMatchObject({ ok: true, service: 'moon-cards' });
    expect(Number.isNaN(Date.parse(healthBody.time))).toBe(false);

    const statusBefore = await request('/api/auth/status');
    expect(await statusBefore.json()).toEqual({
      initialized: false,
      authenticated: false,
      user: null,
    });

    const badSetup = await request('/api/auth/setup', {
      method: 'POST',
      body: { username: 'a', password: '123' },
    });
    expect(badSetup.status).toBe(400);

    const setup = await request('/api/auth/setup', {
      method: 'POST',
      body: { username: '  alice  ', password: 'secret1' },
    });
    expect(setup.status).toBe(201);
    const setupCookie = setup.headers.get('set-cookie')!;
    expect(setupCookie).toContain('mooncards_session=');
    const cookie = setupCookie.split(';')[0];
    expect(await setup.json()).toMatchObject({
      ok: true,
      user: { username: 'alice', card_style: 'sans', speech_lang: 'es-MX' },
    });

    const statusAfter = await request('/api/auth/status', { headers: { Cookie: cookie } });
    expect(await statusAfter.json()).toMatchObject({
      initialized: true,
      authenticated: true,
      user: { username: 'alice' },
    });

    const secondSetup = await request('/api/auth/setup', {
      method: 'POST',
      body: { username: 'bob', password: 'secret2' },
    });
    expect(secondSetup.status).toBe(403);

    const logout = await request('/api/auth/logout', {
      method: 'POST',
      headers: { Cookie: cookie },
    });
    expect(logout.status).toBe(200);
    expect(logout.headers.get('set-cookie')).toContain('mooncards_session=;');

    const wrongLogin = await request('/api/auth/login', {
      method: 'POST',
      body: { username: 'alice', password: 'wrongpw' },
    });
    expect(wrongLogin.status).toBe(401);

    const login = await request('/api/auth/login', {
      method: 'POST',
      body: { username: 'alice', password: 'secret1' },
    });
    expect(login.status).toBe(200);
    const loginCookie = login.headers.get('set-cookie')!;
    expect(loginCookie).toContain('mooncards_session=');
    const session = loginCookie.split(';')[0];

    const listBefore = await request('/api/keys', { headers: { Cookie: session } });
    expect(await listBefore.json()).toEqual({ keys: [] });

    const mint = await request('/api/keys', {
      method: 'POST',
      headers: { Cookie: session },
      body: { name: 'MCP Agent' },
    });
    expect(mint.status).toBe(201);
    const minted = (await mint.json()) as {
      api_key: string;
      key: { id: number; name: string; lookup: string };
    };
    expect(minted.api_key.startsWith('mc_')).toBe(true);
    expect(minted.api_key.split('_')).toHaveLength(3);
    expect(minted.key.name).toBe('MCP Agent');

    const cards = await request('/api/v1/cards.json', {
      headers: { Authorization: `Bearer ${minted.api_key}` },
    });
    expect(cards.status).toBe(200);
    expect(await cards.json()).toMatchObject({ cards: [], total: 0, page: 1, per_page: 50 });

    const invalidBearer = await request('/api/v1/cards.json', {
      headers: { Authorization: 'Bearer mc_dead_beef' },
    });
    expect(invalidBearer.status).toBe(401);

    const keys = await request('/api/keys', { headers: { Cookie: session } });
    const keysBody = (await keys.json()) as {
      keys: Array<{ id: number; last_used_at: string | null }>;
    };
    expect(keysBody.keys[0].last_used_at).not.toBeNull();

    const revoked = await request(`/api/keys/${minted.key.id}`, {
      method: 'DELETE',
      headers: { Cookie: session },
    });
    expect(revoked.status).toBe(200);
    const afterRevoke = await request('/api/v1/cards.json', {
      headers: { Authorization: `Bearer ${minted.api_key}` },
    });
    expect(afterRevoke.status).toBe(401);
  });

  it('handles card CRUD, context omit vs null clear, filtering, and Markdown export', async () => {
    const cookie = await setupAccount();

    const createdRes = await request('/api/v1/cards.json', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: {
        front: '  Chido  ',
        back: ' Cool ',
        context: '  México  ',
        tags: 'Spanish, #Slang, spanish',
        flagged: true,
      },
    });
    expect(createdRes.status).toBe(201);
    const createdBody = (await createdRes.json()) as {
      card: { uuid: string; context: string | null; tags: string[]; flagged: boolean };
    };
    const created = createdBody.card;
    expect(created).toMatchObject({
      front: 'Chido',
      back: 'Cool',
      context: 'México',
      tags: ['slang', 'spanish'],
      flagged: true,
    });
    const uuid = created.uuid;

    const getRes = await request(`/api/v1/cards/${uuid}.json`, { headers: { Cookie: cookie } });
    expect(await getRes.json()).toEqual({ card: created });

    const flaggedPatch = await request(`/api/v1/cards/${uuid}.json`, {
      method: 'PATCH',
      headers: { Cookie: cookie },
      body: { flagged: false },
    });
    expect(await flaggedPatch.json()).toMatchObject({
      card: { context: 'México', flagged: false },
    });

    const clearRes = await request('/api/v1/cards.json', {
      method: 'PATCH',
      headers: { Cookie: cookie },
      body: { uuid, context: null },
    });
    expect(await clearRes.json()).toMatchObject({ card: { context: null, flagged: false } });

    const setRes = await request(`/api/v1/cards/${uuid}.json`, {
      method: 'PATCH',
      headers: { Cookie: cookie },
      body: { context: ' slang ', tags: ['Food', 'food'] },
    });
    expect(await setRes.json()).toMatchObject({
      card: { context: 'slang', tags: ['food'] },
    });

    const badPatch = await request(`/api/v1/cards/${uuid}.json`, {
      method: 'PATCH',
      headers: { Cookie: cookie },
      body: { context: 42 },
    });
    expect(badPatch.status).toBe(400);

    const mdRes = await request(`/api/v1/cards/${uuid}.md`, { headers: { Cookie: cookie } });
    expect(mdRes.status).toBe(200);
    expect(mdRes.headers.get('content-type')).toContain('text/markdown');
    const md = await mdRes.text();
    expect(md).toContain(`uuid: ${uuid}`);
    expect(md).toContain('tags: [food]');
    expect(md).toContain('Chido');
    expect(md).toContain('Cool');

    const listRes = await request('/api/v1/cards.json?search=%23food', {
      headers: { Cookie: cookie },
    });
    const listBody = (await listRes.json()) as {
      total: number;
      cards: Array<{ uuid: string }>;
    };
    expect(listBody.total).toBe(1);
    expect(listBody.cards[0].uuid).toBe(uuid);

    const tagsRes = await request('/api/v1/tags.json', { headers: { Cookie: cookie } });
    expect(await tagsRes.json()).toMatchObject({
      tags: ['food'],
      summaries: [{ name: 'food', total: 1, due: 0, new_count: 1 }],
    });

    const deleteRes = await request(`/api/v1/cards/${uuid}.json`, {
      method: 'DELETE',
      headers: { Cookie: cookie },
    });
    expect(await deleteRes.json()).toEqual({ ok: true });

    const gone = await request(`/api/v1/cards/${uuid}.json`, { headers: { Cookie: cookie } });
    expect(gone.status).toBe(404);
  });

  it('replays offline sync, skips duplicate client reviews, rejects stale reviews, and schedules FSRS', async () => {
    const cookie = await setupAccount();
    const now = new Date().toISOString();

    const createMutation = {
      id: 'm1',
      type: 'create',
      card_uuid: 'local-1',
      front: 'Chido',
      back: 'Cool',
      tags: ['Slang'],
      context: '  México  ',
      timestamp: '2026-01-01T00:00:00.000Z',
    };
    const sync1 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [createMutation], reviews: [] },
    });
    expect(sync1.status).toBe(200);
    const body1 = (await sync1.json()) as SyncResponse;
    expect(body1.applied_mutations).toBe(1);
    expect(body1.cards).toHaveLength(1);
    expect(body1.cards[0]).toMatchObject({
      uuid: 'local-1',
      context: 'México',
      tags: ['slang'],
    });

    const dueRes = await request('/api/v1/review/due.json?include_new=1', {
      headers: { Cookie: cookie },
    });
    expect(await dueRes.json()).toMatchObject({ new_total: 1, due_total: 0 });

    const badSync = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [{ ...createMutation, context: 42 }] },
    });
    expect(badSync.status).toBe(400);

    const review1 = {
      client_review_id: 'rev-1',
      card_uuid: 'local-1',
      rating: 'Good',
      mode: 'flashcard',
      reviewed_at: now,
    };
    const sync2 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [], reviews: [review1] },
    });
    expect(sync2.status).toBe(200);
    const body2 = (await sync2.json()) as SyncResponse;
    expect(body2.applied_reviews).toBe(1);
    expect(body2.skipped_reviews).toBe(0);
    const reviewedCard = body2.cards[0];
    expect(reviewedCard.times_reviewed).toBe(1);
    expect(reviewedCard.last_rating).toBe('Good');
    expect(reviewedCard.scheduled_days).toBe(3);
    expect(reviewedCard.stability).toBeCloseTo(3.173, 5);
    expect(reviewedCard.last_reviewed).not.toBeNull();
    expect(reviewedCard.next_due).not.toBeNull();

    const sync3 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { reviews: [review1] },
    });
    const body3 = (await sync3.json()) as SyncResponse;
    expect(body3.applied_reviews).toBe(0);
    expect(body3.skipped_reviews).toBe(1);
    expect(body3.cards[0].times_reviewed).toBe(1);

    const staleReview = {
      client_review_id: 'rev-stale',
      card_uuid: 'local-1',
      rating: 'Again',
      mode: 'flashcard',
      reviewed_at: '2020-01-01T00:00:00.000Z',
    };
    const sync4 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { reviews: [staleReview] },
    });
    const body4 = (await sync4.json()) as SyncResponse;
    expect(body4.applied_reviews).toBe(0);
    expect(body4.skipped_reviews).toBe(1);
    expect(body4.cards[0].times_reviewed).toBe(1);
    expect(body4.cards[0].last_rating).toBe('Good');

    const updatePreserve = {
      id: 'm2',
      type: 'update',
      card_uuid: 'local-1',
      flagged: true,
      timestamp: '2026-01-02',
    };
    const sync5 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [updatePreserve] },
    });
    const body5 = (await sync5.json()) as SyncResponse;
    expect(body5.cards[0]).toMatchObject({ context: 'México', flagged: true });

    const updateClear = {
      id: 'm3',
      type: 'update',
      card_uuid: 'local-1',
      context: null,
      timestamp: '2026-01-03',
    };
    const sync6 = await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [updateClear] },
    });
    expect(await sync6.json()).toMatchObject({ cards: [{ context: null }] });

    const updateContext = {
      id: 'm4',
      type: 'update',
      card_uuid: 'local-1',
      context: ' slang ',
      timestamp: '2026-01-04',
    };
    await request('/api/sync', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { mutations: [updateContext] },
    });

    const direct = await request('/api/v1/review/local-1.json', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { rating: 'Easy', reviewed_at: new Date().toISOString() },
    });
    expect(direct.status).toBe(200);
    const directBody = (await direct.json()) as {
      status: string;
      card: { times_reviewed: number; context: string | null };
    };
    expect(directBody.status).toBe('applied');
    expect(directBody.card.times_reviewed).toBe(2);
    expect(directBody.card.context).toBe('slang');

    const staleHttp = await request('/api/v1/review/local-1.json', {
      method: 'POST',
      headers: { Cookie: cookie },
      body: { rating: 'Good', reviewed_at: '2020-01-01T00:00:00.000Z' },
    });
    expect(staleHttp.status).toBe(409);
    const staleBody = (await staleHttp.json()) as { error: string };
    expect(staleBody.error).toContain('Stale');
  });

  it('exposes MCP Streamable HTTP tools with Moon Cards branding', async () => {
    await setupAccount();
    const row = await db
      .prepare('SELECT id, username, card_style, speech_lang FROM users LIMIT 1')
      .first<{
        id: number;
        username: string;
        card_style: 'sans' | 'serif' | 'mono';
        speech_lang: string;
      }>();
    const user: AuthUser = { ...row!, authMethod: 'api_key' };

    const server = createMcpServer(db, user);
    const client = new Client({ name: 'test', version: '1' });
    const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
    await server.connect(serverTransport);
    await client.connect(clientTransport);

    const call = async (name: string, args: Record<string, unknown>) => {
      const result = await client.callTool({ name, arguments: args });
      if (
        result.isError ||
        !Array.isArray(result.content) ||
        result.content[0]?.type !== 'text'
      ) {
        throw new Error(`MCP call failed: ${name}`);
      }
      return JSON.parse(result.content[0].text) as unknown;
    };

    try {
      expect(client.getServerVersion()?.name).toBe('moon-cards');

      const created = (await call('create_card', {
        front: 'Hola',
        back: 'Hello',
        context: ' greeting ',
        tags: ['Spanish'],
        flagged: true,
      })) as { card: { uuid: string; context: string; tags: string[]; flagged: boolean } };
      expect(created.card).toMatchObject({
        context: 'greeting',
        tags: ['spanish'],
        flagged: true,
      });
      const uuid = created.card.uuid;

      expect(await call('list_cards', { search: '#spanish' })).toMatchObject({
        total: 1,
        cards: [{ uuid, front: 'Hola' }],
      });

      expect(await call('review_card', { uuid, rating: 'Good' })).toMatchObject({
        status: 'applied',
        card: {
          uuid,
          times_reviewed: 1,
          last_rating: 'Good',
          scheduled_days: 3,
        },
      });

      expect(await call('get_study_stats', {})).toMatchObject({
        total_cards: 1,
        new_cards: 0,
        scheduled_cards: 1,
        reviews_last_30_days: 1,
        tags: [{ name: 'spanish', total: 1, due: 0, new_count: 0 }],
        hardest_cards: [{ uuid, last_rating: 'Good' }],
        flagged_cards: [{ uuid }],
      });
    } finally {
      await client.close();
      await server.close();
    }
  });

  const chatCard = {
    uuid: 'current',
    front: 'Chido',
    back: 'Cool',
    tags: ['mexico'],
    context: '  México  ',
  };
  const chatRequest: ChatRequest = {
    card_uuid: 'current',
    card_snapshot: { front: 'offline', back: 'answer', context: 'unsynced notes', tags: [] },
    messages: [{ role: 'user', content: 'Check regional usage and improve this card.' }],
  };
  const toolCall = (name: string, args: object) => ({ name, arguments: args });

  describe('card chat tool loop', () => {
    it('requires authentication and rejects invalid roles or empty prompts without calling AI', async () => {
      await seedTwoUsers();
      const unauth = await request('/api/chat', {
        method: 'POST',
        body: { messages: [{ role: 'user', content: 'hi' }] },
      });
      expect(unauth.status).toBe(401);

      for (const messages of [
        [],
        [{ role: 'system', content: 'x' }],
        [{ role: 'user', content: ' ' }],
      ]) {
        const res = await request('/api/chat', {
          method: 'POST',
          headers: { Authorization: 'Bearer test-only' },
          body: { messages },
        });
        expect(res.status).toBe(400);
      }
      expect(run).not.toHaveBeenCalled();
    });

    it('prefers the stored card, grounds via web_search on the primary model, and forwards tool call IDs', async () => {
      const { oneId } = await seedTwoUsers();
      await createCard(db, oneId, chatCard);

      run
        .mockResolvedValueOnce({
          choices: [
            {
              message: {
                content: null,
                tool_calls: [
                  {
                    id: 'search-1',
                    function: {
                      name: 'web_search',
                      arguments: '{"query":"chido","limit":12}',
                    },
                  },
                ],
              },
            },
          ],
        })
        .mockResolvedValueOnce({ response: 'Used informally.' });
      const source = { url: 'https://example.org/chido', title: 'Dictionary' };
      websearch.mockResolvedValue(
        Response.json({
          items: [
            { ...source, description: 'x'.repeat(999) },
            source,
            { url: 'javascript:bad()' },
          ],
        }),
      );

      const res = await request('/api/chat', {
        method: 'POST',
        headers: { Authorization: 'Bearer test-only' },
        body: chatRequest,
      });
      expect(res.status).toBe(200);
      expect(res.headers.get('cache-control')).toBe('no-store');
      expect(await res.json()).toEqual({
        reply: 'Used informally.',
        sources: [source],
        mutated: false,
        actions: [],
      });

      expect(websearch).toHaveBeenCalledWith({ gatewayId: 'default', query: 'chido', limit: 6 });
      expect(run).toHaveBeenCalledTimes(2);
      expect(run.mock.calls[0][0]).toBe('@cf/qwen/qwen3.8-27b');
      expect(run.mock.calls[0][1].chat_template_kwargs).toEqual({ enable_thinking: false });
      const secondInput = run.mock.calls[1][1] as {
        messages: Array<{ role: string; content: string; tool_call_id?: string }>;
      };
      expect(secondInput.messages[0].content).toContain('México');
      expect(secondInput.messages[0].content).not.toContain('unsynced notes');
      expect(secondInput.messages.at(-1)).toMatchObject({
        role: 'tool',
        tool_call_id: 'search-1',
      });
      expect(secondInput.messages.at(-1)?.content).toContain('x'.repeat(600));
      expect(secondInput.messages.at(-1)?.content).not.toContain('x'.repeat(601));
    });

    it('uses the snapshot, falls back on model failure, and tolerates unavailable web search', async () => {
      const { oneId } = await seedTwoUsers();
      run
        .mockRejectedValueOnce(new Error('model busy'))
        .mockResolvedValueOnce({ tool_calls: [toolCall('web_search', { query: 'test' })] })
        .mockResolvedValueOnce({ response: 'Could not verify.' });
      websearch.mockRejectedValue(new Error('unavailable'));

      const result = await runCardChat(env, oneId, chatRequest);
      expect(result.reply).toBe('Could not verify.');
      expect(result.sources).toEqual([]);
      const firstInput = run.mock.calls[0][1] as {
        messages: Array<{ role: string; content: string }>;
      };
      expect(firstInput.messages[0].content).toContain('unsynced notes');
      expect(firstInput.messages[0].content).toContain('offline');
      expect(run.mock.calls[1][0]).toBe('@cf/meta/llama-3.3-70b-instruct-fp8-fast');
      expect(run.mock.calls[2][0]).toBe('@cf/meta/llama-3.3-70b-instruct-fp8-fast');
      const thirdInput = run.mock.calls[2][1] as {
        messages: Array<{ role: string; content: string }>;
      };
      expect(thirdInput.messages.at(-1)?.content).toContain('Web search is unavailable');
    });

    it('falls back when the primary response fails strict parsing', async () => {
      const { oneId } = await seedTwoUsers();
      run
        .mockResolvedValueOnce({ choices: [] })
        .mockResolvedValueOnce({ response: 'Fallback worked.' });
      const result = await runCardChat(env, oneId, chatRequest);
      expect(result.reply).toBe('Fallback worked.');
      expect(run.mock.calls[1][0]).toBe('@cf/meta/llama-3.3-70b-instruct-fp8-fast');
    });

    it('uses only the submitted conversation and starts each request with fresh sources and actions', async () => {
      const { oneId } = await seedTwoUsers();
      run
        .mockResolvedValueOnce({
          tool_calls: [
            toolCall('web_search', { query: 'informal greeting' }),
            toolCall('create_card', { front: 'A', back: 'B' }),
          ],
        })
        .mockResolvedValueOnce({ response: 'Saved' })
        .mockResolvedValueOnce({ response: 'New reply' });
      websearch.mockResolvedValue(Response.json({ items: [{ url: 'https://example.org/' }] }));

      const first = await runCardChat(env, oneId, {
        messages: [
          { role: 'user', content: 'Earlier question' },
          { role: 'assistant', content: 'Earlier reply' },
          { role: 'user', content: 'Search and add a card' },
        ],
      });
      expect(first.sources).toHaveLength(1);
      expect(first.actions).toHaveLength(1);
      expect(first.mutated).toBe(true);
      const firstInput = run.mock.calls[0][1] as {
        messages: Array<{ role: string; content: string }>;
      };
      expect(firstInput.messages[2]).toEqual({ role: 'assistant', content: 'Earlier reply' });
      expect(firstInput.messages).toHaveLength(4);

      const second = await request('/api/chat', {
        method: 'POST',
        headers: { Authorization: 'Bearer test-only' },
        body: { messages: [{ role: 'user', content: 'New question' }] },
      });
      expect(second.status).toBe(200);
      expect(await second.json()).toEqual({
        reply: 'New reply',
        sources: [],
        actions: [],
        mutated: false,
      });
      const secondInput = run.mock.calls[2][1] as {
        messages: Array<{ role: string; content: string }>;
      };
      expect(secondInput.messages.slice(1)).toEqual([{ role: 'user', content: 'New question' }]);
    });

    it('executes validated tools in order and keeps card writes user-scoped', async () => {
      const { oneId, twoId } = await seedTwoUsers();
      await createCard(db, oneId, chatCard);
      await createCard(db, oneId, { ...chatCard, uuid: 'extra' });
      await createCard(db, twoId, { ...chatCard, uuid: 'other', front: 'Private' });

      run
        .mockResolvedValueOnce({
          tool_calls: [
            toolCall('search_cards', { tags: ['mexico'] }),
            toolCall('update_card', { uuid: 'current', back: 'Cool!', flagged: true }),
            toolCall('create_card', { front: 'Órale', back: 'Wow', context: ' CDMX ' }),
            toolCall('delete_card', { uuid: 'extra' }),
            toolCall('delete_card', { uuid: 'other' }),
            toolCall('create_card', { front: 'incomplete' }),
          ],
        })
        .mockResolvedValueOnce({ response: 'Changes saved.' });

      const result = await runCardChat(env, oneId, chatRequest);
      expect(result.mutated).toBe(true);
      expect(result.reply).toBe('Changes saved.');
      expect(result.actions).toMatchObject([
        {
          type: 'update_card',
          uuid: 'current',
          card: { back: 'Cool!', flagged: true, context: 'México' },
        },
        { type: 'create_card', card: { front: 'Órale', back: 'Wow', context: 'CDMX' } },
        { type: 'delete_card', uuid: 'extra' },
      ]);
      expect(await getAllActiveCards(db, oneId)).toHaveLength(2);
      expect(await getAllActiveCards(db, twoId)).toHaveLength(1);
      expect(await getCardByUuid(db, twoId, 'other')).not.toBeNull();
      expect(await getCardByUuid(db, oneId, 'extra')).toBeNull();

      const secondInput = run.mock.calls[1][1] as {
        messages: Array<{ role: string; name?: string; content: string }>;
      };
      const searchMessage = secondInput.messages.find(
        (message) => message.role === 'tool' && message.name === 'search_cards',
      );
      expect(searchMessage?.content).toContain('Chido');
      expect(searchMessage?.content).not.toContain('Private');
    });

    it('stops a looping model after six turns, omits tools on turn six, and dedupes creates', async () => {
      const { oneId } = await seedTwoUsers();
      run.mockResolvedValue({ tool_calls: [toolCall('create_card', { front: 'A', back: 'B' })] });

      const result = await runCardChat(env, oneId, chatRequest);
      expect(run).toHaveBeenCalledTimes(6);
      expect(result.actions).toHaveLength(1);
      expect(result.reply).toBe('I reached the tool limit. Please narrow your question.');
      expect(await getAllActiveCards(db, oneId)).toHaveLength(1);

      const sixthInput = run.mock.calls[5][1] as {
        tools?: unknown;
        messages: Array<{ role: string; content: string }>;
      };
      expect(sixthInput.tools).toBeUndefined();
      expect(sixthInput.messages[0].content).toContain(
        'Answer now using the results so far. No more tools.',
      );
    });

    it('reports committed actions even when the model fails afterwards', async () => {
      const { oneId } = await seedTwoUsers();
      run
        .mockResolvedValueOnce({
          tool_calls: [toolCall('create_card', { front: 'A', back: 'B' })],
        })
        .mockRejectedValue(new Error('busy'));

      const result = await runCardChat(env, oneId, chatRequest);
      expect(result.actions).toHaveLength(1);
      expect(result.mutated).toBe(true);
      expect(result.reply).toContain('saved');
      const cards = await getAllActiveCards(db, oneId);
      expect(cards).toHaveLength(1);
      expect(cards[0].context).toContain('offline');
    });
  });
});
