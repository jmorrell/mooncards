import { describe, expect, it } from 'vitest';
import {
  buildMcpConfig,
  choiceBuildOptions,
  choiceIsShort,
  computeTagSummaries,
  fsrsOutcomes,
  fsrsRate,
  parseRating,
  practiceAdvanceSession,
  practiceBuildSession,
  practiceReadyCount,
  practiceSelect,
  searchFilterCards,
  starterDeck,
  syncReconcile,
  syncReplayPending,
  validateServerUrl,
  workerBuildChatPrompt,
  workerFormatWebSearch,
  workerParseAiResponse,
  type CardRecord,
  type PendingMutation,
  type PendingReview,
  type PracticeConfig,
  type StudySession,
} from '../src/shared/core.js';

function card(overrides: Partial<CardRecord> = {}): CardRecord {
  return {
    uuid: 'c1',
    front: 'Front',
    back: 'Back',
    context: null,
    tags: [],
    flagged: false,
    fsrs_state: 0,
    stability: 0,
    difficulty: 0,
    elapsed_days: 0,
    scheduled_days: 0,
    learning_steps: 0,
    reps: 0,
    lapses: 0,
    last_reviewed: null,
    next_due: null,
    times_reviewed: 0,
    last_rating: null,
    created_at: '2026-08-01T23:58:00.000Z',
    updated_at: '2026-08-01T23:58:00.000Z',
    ...overrides,
  };
}

describe('MoonBit core: FSRS', () => {
  it('matches the FSRS-5 golden 5-step vector', () => {
    const start = Date.parse('2026-08-01T23:58:00.000Z');
    const DAY = 86_400_000;
    const base = card({ uuid: 'golden', front: 'front', back: 'back' });
    const days = (card: CardRecord, now: number) =>
      fsrsOutcomes(card, now).map((outcome) => outcome.scheduled_days);

    const step0 = fsrsOutcomes(base, start);
    expect(step0.map((c) => c.scheduled_days)).toEqual([1, 2, 3, 16]);
    const c0 = fsrsRate(base, 'Good', start);
    expect(c0.scheduled_days).toBe(3);
    expect(c0.stability).toBeCloseTo(3.173, 7);
    expect(c0.difficulty).toBeCloseTo(5.28243442, 8);
    expect(c0.last_rating).toBe('Good');
    expect(c0.times_reviewed).toBe(1);

    const t1 = start + 3 * DAY;
    expect(days(c0, t1)).toEqual([1, 5, 11, 26]);
    const c1 = fsrsRate(c0, 'Again', t1);
    expect(c1.scheduled_days).toBe(1);
    expect(c1.stability).toBeCloseTo(1.05556109, 8);
    expect(c1.difficulty).toBeCloseTo(6.79693258, 8);
    expect(c1.lapses).toBe(1);

    expect(days(c1, t1)).toEqual([1, 2, 3, 4]);
    const c2 = fsrsRate(c1, 'Hard', t1);
    expect(c2.scheduled_days).toBe(2);
    expect(c2.stability).toBeCloseTo(1.05556109, 8);
    expect(c2.difficulty).toBeCloseTo(7.29785961, 8);

    const t3 = start + 6 * DAY;
    expect(days(c2, t3)).toEqual([1, 2, 6, 15]);
    const c3 = fsrsRate(c2, 'Easy', t3);
    expect(c3.scheduled_days).toBe(15);
    expect(c3.stability).toBeCloseTo(15.12159898, 8);
    expect(c3.difficulty).toBeCloseTo(6.8426718, 8);

    const t4 = start + 26 * DAY;
    expect(days(c3, t4)).toEqual([3, 22, 44, 103]);
    const c4 = fsrsRate(c3, 'Good', t4);
    expect(c4.scheduled_days).toBe(44);
    expect(c4.stability).toBeCloseTo(44.45302796, 8);
    expect(c4.difficulty).toBeCloseTo(6.82602822, 8);
    expect(c4.next_due).toBe('2026-10-10T23:58:00.000Z');
  });

  it('parses rating names and aliases', () => {
    expect(parseRating('again')).toBe('Again');
    expect(parseRating(' Hard ')).toBe('Hard');
    expect(parseRating('3')).toBe('Good');
    expect(parseRating('4')).toBe('Easy');
    expect(parseRating('bogus')).toBeNull();
  });
});

describe('MoonBit core: choices', () => {
  const testCard = (uuid: string, front: string, back: string) =>
    card({ uuid, front, back, tags: ['food'], created_at: '2026-12-08T12:00:00.000Z' });

  it('checks short-answer eligibility including UTF-16 limits and images', () => {
    expect(choiceIsShort('La cuenta, por favor')).toBe(true);
    expect(choiceIsShort('  Right now  ')).toBe(true);
    expect(choiceIsShort('   ')).toBe(false);
    expect(choiceIsShort('Line 1\nLine 2')).toBe(false);
    expect(choiceIsShort('x'.repeat(80))).toBe(true);
    expect(choiceIsShort('x'.repeat(81))).toBe(false);
    expect(choiceIsShort('😀'.repeat(40))).toBe(true);
    expect(choiceIsShort('😀'.repeat(41))).toBe(false);
    expect(choiceIsShort('![image](https://example.com/' + 'x'.repeat(100) + ')')).toBe(true);
  });

  it('builds four unique options with one correct answer and supports reverse mode', () => {
    const pool = [
      testCard('1', 'La cuenta', 'The check'),
      testCard('2', 'Con todo', 'With everything'),
      testCard('3', 'Para llevar', 'To go'),
      testCard('4', 'Sin cebolla', 'Without onion'),
    ];
    const options = choiceBuildOptions(pool[0], pool, false, 42);
    expect(options).not.toBeNull();
    expect(options).toHaveLength(4);
    const correct = options!.filter((option) => option.correct);
    expect(correct).toHaveLength(1);
    expect(correct[0]).toMatchObject({ content: 'The check', rating: 'Hard' });
    for (const wrong of options!.filter((option) => !option.correct)) {
      expect(wrong.rating).toBe('Again');
    }
    expect(new Set(options!.map((option) => option.content)).size).toBe(4);

    const reversed = choiceBuildOptions(pool[0], pool, true, 9);
    expect(reversed).not.toBeNull();
    expect(reversed!.filter((option) => option.correct)[0].content).toBe('La cuenta');

    expect(choiceBuildOptions(pool[0], pool.slice(0, 2), false, 1)).toBeNull();
    expect(choiceBuildOptions(pool[0], pool, false, 42)).toEqual(options);
  });
});

describe('MoonBit core: practice, search, and tag summaries', () => {
  const start = Date.parse('2026-08-01T23:58:00.000Z');
  const makeCards = () => {
    const cards: CardRecord[] = [];
    for (let i = 0; i < 8; i++) {
      cards.push(
        card({
          uuid: `id-${i}`,
          front: `Card ${i}`,
          back: `Answer ${i}`,
          tags: ['shared'],
          created_at: `2026-01-0${i + 1}`,
        }),
      );
    }
    for (let i = 0; i < 4; i++) {
      cards[i] = { ...cards[i], next_due: `2026-01-0${i + 1}T00:00:00Z` };
    }
    cards[7] = { ...cards[7], next_due: '2029-01-01T00:00:00Z' };
    return cards;
  };

  it('selects queues by mode and builds/advances study sessions', () => {
    const cards = makeCards();
    const config: PracticeConfig = {
      selected_tags: ['shared'],
      card_count: 5,
      reverse_cards: true,
      multiple_choice: true,
      shuffle: false,
      queue_mode: 'mix',
    };
    expect(practiceReadyCount(cards, config, start)).toBe(5);

    const reversedCards = [...cards].reverse();
    expect(practiceSelect(reversedCards, config, start, false, 1).map((c) => c.uuid)).toEqual([
      'id-0',
      'id-1',
      'id-2',
      'id-4',
      'id-5',
    ]);
    const dueFirst = practiceSelect(
      reversedCards,
      { ...config, queue_mode: 'due-first' },
      start,
      false,
      1,
    );
    expect(dueFirst.map((c) => c.uuid)).toEqual(['id-0', 'id-1', 'id-2', 'id-3', 'id-4']);
    const newOnlyConfig: PracticeConfig = { ...config, queue_mode: 'new-only' };
    expect(practiceReadyCount(cards, newOnlyConfig, start)).toBe(3);
    expect(practiceSelect(reversedCards, newOnlyConfig, start, false, 1).map((c) => c.uuid)).toEqual(
      ['id-4', 'id-5', 'id-6'],
    );
    expect(practiceSelect([cards[7]], newOnlyConfig, start, true, 1)).toHaveLength(1);

    const session = practiceBuildSession(reversedCards, config, start, false, 1);
    expect(session.items.map((item) => item.reversed)).toEqual([false, true, false, true, false]);
    expect(session.items.map((item) => item.choice)).toEqual([true, true, false, false, true]);
    expect(session.finished).toBe(false);

    const manual: StudySession = {
      items: [
        { card_uuid: 'a', reversed: true, choice: true },
        { card_uuid: 'b', reversed: false, choice: false },
      ],
      tags: [],
      again_count: 0,
      hard_count: 0,
      good_count: 0,
      easy_count: 0,
      finished: false,
    };
    const afterAgain = practiceAdvanceSession(manual, 'Again');
    expect(afterAgain.items.map((item) => item.card_uuid)).toEqual(['b', 'a']);
    expect(afterAgain.items[1].choice).toBe(false);
    expect(afterAgain.items[1].reversed).toBe(true);
    expect(afterAgain.again_count).toBe(1);
    const afterGood = practiceAdvanceSession(afterAgain, 'Good');
    const afterEasy = practiceAdvanceSession(afterGood, 'Easy');
    expect(afterEasy.finished).toBe(true);
    expect(afterEasy.good_count).toBe(1);
    expect(afterEasy.easy_count).toBe(1);
  });

  it('filters cards with search syntax and computes tag summaries', () => {
    const due = {
      ...card({
        uuid: 'due',
        front: 'Ahorita',
        back: 'Right now',
        tags: ['slang', 'travel'],
        flagged: true,
        created_at: '2026-01-01T00:00:00.000Z',
      }),
      next_due: '2026-08-01T23:00:00.000Z',
    };
    const other = card({
      uuid: 'other',
      front: 'Ahorita',
      back: 'Later',
      tags: ['slang'],
      created_at: '2026-01-02T00:00:00.000Z',
    });
    expect(searchFilterCards([due, other], 'Right #Slang #travel IS:flagged is:due', start)).toEqual([
      due,
    ]);
    expect(searchFilterCards([due, other], 'is:new ahorita', start)).toEqual([other]);
    expect(searchFilterCards([due, other], '#slang #other', start)).toEqual([]);
    expect(searchFilterCards([due, other], '', start)).toHaveLength(2);

    const summaries = computeTagSummaries([due, other], start);
    expect(summaries.map((tag) => [tag.name, tag.total, tag.due, tag.new_count])).toEqual([
      ['slang', 2, 1, 1],
      ['travel', 1, 1, 0],
    ]);
    const byReady = computeTagSummaries([due, other], start, true);
    expect(byReady.map((tag) => tag.name)).toEqual(['slang', 'travel']);
  });
});

describe('MoonBit core: offline sync replay and reconciliation', () => {
  it('replays mutations and reviews in order, preserving omitted context and clearing null', () => {
    const create: PendingMutation = {
      id: '1',
      type: 'create',
      card_uuid: 'a',
      front: '  Chido  ',
      back: 'Cool',
      tags: ['Slang'],
      context: '  México  ',
      timestamp: '2026-12-01T00:00:00Z',
    };
    const update: PendingMutation = {
      id: '2',
      type: 'update',
      card_uuid: 'a',
      flagged: true,
      timestamp: '2026-12-02T00:00:00Z',
    };
    const review: PendingReview = {
      client_review_id: 'r',
      card_uuid: 'a',
      rating: 'Good',
      mode: 'flashcard',
      reviewed_at: '2026-12-03T00:00:00Z',
    };
    const replayed = syncReplayPending([], [create, update], [review], 0);
    expect(replayed).toHaveLength(1);
    expect(replayed[0]).toMatchObject({
      uuid: 'a',
      front: 'Chido',
      back: 'Cool',
      tags: ['slang'],
      context: 'México',
      flagged: true,
      times_reviewed: 1,
      last_rating: 'Good',
      last_reviewed: '2026-12-03T00:00:00.000Z',
      next_due: '2026-12-06T00:00:00.000Z',
    });

    const cleared = syncReplayPending(
      replayed,
      [{ id: '3', type: 'update', card_uuid: 'a', context: null, timestamp: '2026-12-04' }],
      [],
      0,
    );
    expect(cleared[0].context).toBeNull();
    expect(replayed[0].context).toBe('México');
  });

  it('reconciles sent items and replays newer queued changes', () => {
    const stamp = '2026-08-01T23:58:00.000Z';
    const serverCards = [
      card({ uuid: 'a', front: 'sent', back: 'one', tags: ['slang'] }),
      card({ uuid: 'c', front: 'x', back: 'y' }),
    ];
    const sentUpdate: PendingMutation = {
      id: 'sent',
      type: 'update',
      card_uuid: 'a',
      front: 'sent',
      timestamp: stamp,
    };
    const update: PendingMutation = {
      id: 'update',
      type: 'update',
      card_uuid: 'a',
      back: 'newer',
      context: null,
      flagged: true,
      timestamp: stamp,
    };
    const create: PendingMutation = {
      id: 'create',
      type: 'create',
      card_uuid: 'b',
      front: 'dos',
      back: 'two',
      tags: ['numbers'],
      timestamp: stamp,
    };
    const del: PendingMutation = {
      id: 'delete',
      type: 'delete',
      card_uuid: 'c',
      timestamp: stamp,
    };
    const review: PendingReview = {
      client_review_id: 'review',
      card_uuid: 'b',
      rating: 'Good',
      mode: 'flashcard',
      reviewed_at: stamp,
    };
    const sentReview: PendingReview = {
      client_review_id: 'sent-review',
      card_uuid: 'a',
      rating: 'Again',
      mode: 'flashcard',
      reviewed_at: stamp,
    };
    const result = syncReconcile(
      serverCards,
      ['sent'],
      ['sent-review'],
      [sentUpdate, update, create, del],
      [sentReview, review],
      Date.parse(stamp),
    );
    expect(result.remaining_mutations.map((m) => m.id)).toEqual(['update', 'create', 'delete']);
    expect(result.remaining_reviews.map((r) => r.client_review_id)).toEqual(['review']);
    expect(result.cards.map((c) => c.uuid)).toEqual(['b', 'a']);
    expect(result.cards[1]).toMatchObject({
      uuid: 'a',
      front: 'sent',
      back: 'newer',
      flagged: true,
      context: null,
    });
    expect(result.cards[0]).toMatchObject({
      uuid: 'b',
      tags: ['numbers'],
      times_reviewed: 1,
      last_rating: 'Good',
    });
  });
});

describe('MoonBit core: starter deck, URLs, MCP config, and chat helpers', () => {
  it('returns the 20-card starter deck', () => {
    const deck = starterDeck();
    expect(deck).toHaveLength(20);
    expect(deck[0].front).toBe('¿Qué onda?');
    expect(deck[0].tags).toContain('spanish');
    expect(deck.every((entry) => entry.front.length > 0 && entry.back.length > 0)).toBe(true);
  });

  it('validates and normalizes server URLs', () => {
    expect(validateServerUrl('  https://cards.example.org/ ')).toBe('https://cards.example.org');
    expect(validateServerUrl('https://cards.example.org/path/')).toBe(
      'https://cards.example.org/path',
    );
    expect(validateServerUrl('http://localhost:3000/')).toBe('http://localhost:3000');
    expect(validateServerUrl('http://127.0.0.1:8787//')).toBe('http://127.0.0.1:8787');
    expect(validateServerUrl('http://[::1]:3000/')).toBe('http://[::1]:3000');
    expect(validateServerUrl('not a server')).toBeNull();
    expect(validateServerUrl('ftp://example.com')).toBeNull();
    expect(validateServerUrl('https://name:secret@cards.example.org')).toBeNull();
    expect(validateServerUrl('https://cards.example.org/?x=1')).toBeNull();
    expect(validateServerUrl('http://example.com')).toBeNull();
    expect(validateServerUrl('HTTPS://example.com')).toBeNull();
  });

  it('builds a valid Moon Cards MCP config', () => {
    const config = JSON.parse(buildMcpConfig('https://cards.example.org', 'a"b\\c'));
    expect(config).toEqual({
      mcpServers: {
        mooncards: {
          headers: { Authorization: 'Bearer a"b\\c' },
          type: 'http',
          url: 'https://cards.example.org/mcp',
        },
      },
    });
  });

  it('builds the chat system prompt and parses Workers AI responses strictly', () => {
    const prompt = workerBuildChatPrompt(JSON.stringify({ front: 'Chido' }));
    expect(prompt).toContain('Moon Cards');
    expect(prompt).toContain('{"front":"Chido"}');

    const openai = workerParseAiResponse(
      JSON.stringify({
        choices: [
          {
            message: {
              content: ' Checking… ',
              tool_calls: [
                {
                  id: 'a',
                  type: 'function',
                  function: { name: 'web_search', arguments: '{"query":"chido"}' },
                },
              ],
            },
          },
        ],
      }),
      'call_',
    );
    expect(openai).toEqual({
      text: 'Checking…',
      calls: [{ id: 'a', name: 'web_search', arguments_json: '{"query":"chido"}' }],
    });

    const flat = workerParseAiResponse(
      JSON.stringify({
        response: null,
        tool_calls: [
          { name: 'search_cards', arguments: { tags: ['mexico'] } },
          { name: 'search_cards', arguments: '{}' },
        ],
      }),
      'call_',
    );
    expect(flat.calls).toHaveLength(2);
    expect(flat.calls[0].id).toBe('call_0');
    expect(flat.calls[1].id).toBe('call_1');
    expect(flat.calls[0].id).not.toBe(flat.calls[1].id);
    expect(JSON.parse(flat.calls[0].arguments_json)).toEqual({ tags: ['mexico'] });
    expect(workerParseAiResponse(JSON.stringify({ response: 'Hello!' }), 'call_')).toEqual({
      text: 'Hello!',
      calls: [],
    });

    for (const args of ['{', '[]', 'null', 42]) {
      expect(() =>
        workerParseAiResponse(
          JSON.stringify({ tool_calls: [{ name: 'delete_card', arguments: args }] }),
          'call_',
        ),
      ).toThrow();
    }
    expect(() => workerParseAiResponse(JSON.stringify({ choices: [] }), 'call_')).toThrow();
    expect(() => workerParseAiResponse(JSON.stringify({ response: '' }), 'call_')).toThrow();
  });

  it('formats web search results with capped descriptions and safe sources', () => {
    const source = { url: 'https://example.org/chido', title: 'Dictionary' };
    const formatted = workerFormatWebSearch(
      JSON.stringify({
        items: [
          { ...source, description: 'x'.repeat(999) },
          source,
          { url: 'javascript:bad()' },
        ],
      }),
      6,
    );
    expect(formatted.sources).toEqual([source]);
    const results = JSON.parse(formatted.text) as Array<Record<string, string>>;
    expect(results).toHaveLength(2);
    expect(results[0].description).toHaveLength(600);
    expect(results[1].description).toBe('');

    const unavailable = workerFormatWebSearch('not json', 4);
    expect(unavailable.sources).toEqual([]);
    expect(unavailable.text).toContain('Web search is unavailable');
  });
});
