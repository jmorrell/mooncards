import {
  computeStudyStats,
  computeTagSummaries,
  fsrsRate,
  normalizeContext,
  normalizeTags,
  normalizeTagsCsv,
  parseRating,
  workerCheckReviewTimestamp,
  workerFilterAndPaginate,
  workerSelectDue,
  type ApiKeyInfo,
  type CardRecord,
  type ContextMode,
  type DailyActivity,
  type PendingMutation,
  type PendingReview,
  type RatingName,
  type ReviewMode,
  type StudyStats,
  type SyncRequest,
  type SyncResponse,
  type TagSummary,
  type UserProfile,
  type ValidatedCardCreate,
  type ValidatedCardPatch,
} from '../shared/core.js';

interface CardRow {
  id: number;
  user_id: number;
  card_uuid: string;
  front: string;
  back: string;
  context: string | null;
  fsrs_state: number;
  stability: number;
  difficulty: number;
  elapsed_days: number;
  scheduled_days: number;
  learning_steps: number;
  reps: number;
  lapses: number;
  last_reviewed: string | null;
  next_due: string | null;
  times_reviewed: number;
  last_rating: string | null;
  flagged: number;
  deleted_at: string | null;
  created_at: string;
  updated_at: string;
  tags_csv?: string | null;
}

function rowToCard(row: CardRow): CardRecord {
  const parsedTags = row.tags_csv
    ? normalizeTags(row.tags_csv.split('\u001f').filter(Boolean))
    : [];
  return {
    uuid: row.card_uuid,
    front: row.front,
    back: row.back,
    context: normalizeContext(row.context),
    tags: parsedTags,
    flagged: Boolean(row.flagged),
    fsrs_state: row.fsrs_state ?? 0,
    stability: row.stability ?? 0,
    difficulty: row.difficulty ?? 0,
    elapsed_days: row.elapsed_days ?? 0,
    scheduled_days: row.scheduled_days ?? 0,
    learning_steps: row.learning_steps ?? 0,
    reps: row.reps ?? 0,
    lapses: row.lapses ?? 0,
    last_reviewed: row.last_reviewed,
    next_due: row.next_due,
    times_reviewed: row.times_reviewed ?? 0,
    last_rating: (row.last_rating as RatingName | null) ?? null,
    created_at: row.created_at,
    updated_at: row.updated_at,
    deleted_at: row.deleted_at,
  };
}

const CARD_SELECT_WITH_TAGS = `
  SELECT c.*,
    (SELECT GROUP_CONCAT(t.name, char(31))
     FROM card_tags ct
     JOIN tags t ON t.id = ct.tag_id
     WHERE ct.card_id = c.id) AS tags_csv
  FROM cards c
`;

export async function getAllActiveCards(db: D1Database, userId: number): Promise<CardRecord[]> {
  const { results } = await db
    .prepare(
      `${CARD_SELECT_WITH_TAGS} WHERE c.user_id = ? AND c.deleted_at IS NULL ORDER BY c.created_at DESC, c.id DESC`,
    )
    .bind(userId)
    .all<CardRow>();
  return results.map((r) => rowToCard(r));
}

export async function getCardByUuid(
  db: D1Database,
  userId: number,
  uuid: string,
): Promise<{ id: number; card: CardRecord } | null> {
  const row = await db
    .prepare(
      `${CARD_SELECT_WITH_TAGS} WHERE c.user_id = ? AND c.card_uuid = ? AND c.deleted_at IS NULL`,
    )
    .bind(userId, uuid)
    .first<CardRow>();
  if (!row) return null;
  return { id: row.id, card: rowToCard(row) };
}

function tagsFromInput(rawTags: string[] | string): string[] {
  return typeof rawTags === 'string' ? normalizeTagsCsv(rawTags) : normalizeTags(rawTags);
}

export async function setCardTags(
  db: D1Database,
  userId: number,
  cardId: number,
  rawTags: string[] | string,
): Promise<string[]> {
  const tags = tagsFromInput(rawTags);
  await db.prepare('DELETE FROM card_tags WHERE card_id = ?').bind(cardId).run();

  for (const name of tags) {
    await db
      .prepare('INSERT OR IGNORE INTO tags (user_id, name) VALUES (?, ?)')
      .bind(userId, name)
      .run();
    const tagRow = await db
      .prepare('SELECT id FROM tags WHERE user_id = ? AND name = ?')
      .bind(userId, name)
      .first<{ id: number }>();
    if (tagRow) {
      await db
        .prepare('INSERT OR IGNORE INTO card_tags (card_id, tag_id) VALUES (?, ?)')
        .bind(cardId, tagRow.id)
        .run();
    }
  }
  return tags;
}

export interface CreateCardInput {
  uuid?: string;
  front: string;
  back: string;
  context?: string | null;
  tags?: string[] | string;
  flagged?: boolean;
}

export function createInputFromValidated(parsed: ValidatedCardCreate): CreateCardInput {
  return {
    uuid: parsed.uuid ?? undefined,
    front: parsed.front,
    back: parsed.back,
    context: parsed.context_mode === 'omit' ? undefined : parsed.context,
    tags: parsed.tags,
    flagged: parsed.flagged,
  };
}

export async function createCard(
  db: D1Database,
  userId: number,
  input: CreateCardInput,
): Promise<CardRecord> {
  const now = new Date().toISOString();
  const uuid = input.uuid?.trim() || crypto.randomUUID();
  const front = input.front.trim();
  const back = input.back.trim();
  const flagged = input.flagged ? 1 : 0;
  const hasContext = input.context !== undefined;

  const row = await db
    .prepare(
      `INSERT INTO cards (user_id, card_uuid, front, back, context, flagged, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id, card_uuid) DO UPDATE SET
         front = excluded.front, back = excluded.back, flagged = excluded.flagged,
         context = CASE WHEN ? THEN excluded.context ELSE cards.context END,
         deleted_at = NULL, updated_at = excluded.updated_at
       RETURNING id`,
    )
    .bind(
      userId,
      uuid,
      front,
      back,
      normalizeContext(input.context ?? null),
      flagged,
      now,
      now,
      Number(hasContext),
    )
    .first<{ id: number }>();
  if (!row) throw new Error('Failed to create card');

  await setCardTags(db, userId, row.id, input.tags ?? []);
  const created = await getCardByUuid(db, userId, uuid);
  if (!created) throw new Error('Failed to retrieve created card');
  return created.card;
}

export async function bulkCreateCards(
  db: D1Database,
  userId: number,
  inputs: CreateCardInput[],
  options: { skipDuplicates?: boolean } = {},
): Promise<{ created: CardRecord[]; skipped: number }> {
  let existingFronts: Set<string> | null = null;
  if (options.skipDuplicates) {
    const { results } = await db
      .prepare('SELECT front FROM cards WHERE user_id = ? AND deleted_at IS NULL')
      .bind(userId)
      .all<{ front: string }>();
    existingFronts = new Set(results.map((r) => r.front.trim().toLowerCase()));
  }

  const created: CardRecord[] = [];
  let skipped = 0;

  for (const item of inputs) {
    const front = (item.front || '').trim();
    const back = (item.back || '').trim();
    if (!front || !back) {
      skipped++;
      continue;
    }
    if (existingFronts) {
      const key = front.toLowerCase();
      if (existingFronts.has(key)) {
        skipped++;
        continue;
      }
      existingFronts.add(key);
    }
    const card = await createCard(db, userId, item);
    created.push(card);
  }

  return { created, skipped };
}

export interface UpdateCardPatch {
  front?: string | null;
  back?: string | null;
  context_mode?: ContextMode;
  context?: string | null;
  tags?: string[] | string | null;
  flagged?: boolean | null;
}

export function updatePatchFromValidated(parsed: ValidatedCardPatch): UpdateCardPatch {
  return {
    front: parsed.front,
    back: parsed.back,
    context_mode: parsed.context_mode,
    context: parsed.context,
    tags: parsed.tags,
    flagged: parsed.flagged,
  };
}

export async function updateCard(
  db: D1Database,
  userId: number,
  uuid: string,
  patch: UpdateCardPatch,
): Promise<CardRecord | null> {
  let contextMode: ContextMode;
  if (patch.context_mode) {
    contextMode = patch.context_mode;
  } else if (patch.context === undefined) {
    contextMode = 'omit';
  } else if (patch.context === null) {
    contextMode = 'clear';
  } else {
    contextMode = 'set';
  }
  const hasContext = contextMode !== 'omit';
  const normalizedContext = hasContext
    ? normalizeContext(contextMode === 'clear' ? null : (patch.context ?? null))
    : null;

  const found = await db
    .prepare(
      `UPDATE cards SET front = COALESCE(?, front), back = COALESCE(?, back),
        flagged = COALESCE(?, flagged),
        context = CASE WHEN ? THEN ? ELSE context END,
        updated_at = ?
       WHERE user_id = ? AND card_uuid = ? AND deleted_at IS NULL
       RETURNING id`,
    )
    .bind(
      patch.front?.trim() ?? null,
      patch.back?.trim() ?? null,
      patch.flagged === undefined || patch.flagged === null ? null : Number(patch.flagged),
      Number(hasContext),
      normalizedContext,
      new Date().toISOString(),
      userId,
      uuid,
    )
    .first<{ id: number }>();
  if (!found) return null;

  if (patch.tags !== undefined && patch.tags !== null) {
    await setCardTags(db, userId, found.id, patch.tags);
  }

  const updated = await getCardByUuid(db, userId, uuid);
  return updated?.card ?? null;
}

export async function deleteCard(
  db: D1Database,
  userId: number,
  uuid: string,
): Promise<boolean> {
  const found = await getCardByUuid(db, userId, uuid);
  if (!found) return false;
  const now = new Date().toISOString();
  await db.prepare('DELETE FROM card_tags WHERE card_id = ?').bind(found.id).run();
  await db
    .prepare('UPDATE cards SET deleted_at = ?, updated_at = ? WHERE id = ?')
    .bind(now, now, found.id)
    .run();
  return true;
}

export interface ListCardsFilter {
  search?: string;
  tags?: string[];
  flagged?: boolean;
  status?: 'all' | 'due' | 'new' | 'scheduled';
  page?: number;
  perPage?: number;
}

export async function listCards(
  db: D1Database,
  userId: number,
  filter: ListCardsFilter = {},
): Promise<{ cards: CardRecord[]; total: number; page: number; per_page: number }> {
  const all = await getAllActiveCards(db, userId);
  const nowMs = Date.now();
  return workerFilterAndPaginate({
    cards: all,
    search: filter.search ?? null,
    or_tags: filter.tags ?? [],
    flagged: filter.flagged ?? null,
    status: filter.status ?? 'all',
    page: filter.page ?? 1,
    per_page: filter.perPage ?? 50,
    now_ms: nowMs,
  });
}

export async function selectDueCards(
  db: D1Database,
  userId: number,
  options: { limit?: number; tags?: string[]; includeNew?: boolean } = {},
): Promise<{ cards: CardRecord[]; due_total: number; new_total: number }> {
  const all = await getAllActiveCards(db, userId);
  return workerSelectDue({
    cards: all,
    limit: options.limit ?? 20,
    tags: options.tags ?? [],
    include_new: options.includeNew ?? true,
    now_ms: Date.now(),
  });
}

export type ReviewOutcomeStatus =
  | 'applied'
  | 'duplicate'
  | 'stale'
  | 'not_found'
  | 'invalid_rating';

export async function applyReviewToDb(
  db: D1Database,
  userId: number,
  cardUuid: string,
  ratingInput: string,
  opts: { clientReviewId?: string; mode?: ReviewMode; reviewedAt?: string } = {},
): Promise<{ status: ReviewOutcomeStatus; card?: CardRecord }> {
  const rating = parseRating(ratingInput);
  if (!rating) return { status: 'invalid_rating' };

  if (opts.clientReviewId) {
    const dup = await db
      .prepare('SELECT id FROM reviews WHERE client_review_id = ?')
      .bind(opts.clientReviewId)
      .first<{ id: number }>();
    if (dup) {
      const existing = await getCardByUuid(db, userId, cardUuid);
      return { status: 'duplicate', card: existing?.card };
    }
  }

  const found = await getCardByUuid(db, userId, cardUuid);
  if (!found) return { status: 'not_found' };

  const check = workerCheckReviewTimestamp({
    last_reviewed: found.card.last_reviewed ?? null,
    requested_reviewed_at: opts.reviewedAt ?? null,
    now_ms: Date.now(),
  });
  if (check.status === 'stale') {
    return { status: 'stale', card: found.card };
  }

  const updated = fsrsRate(found.card, rating, check.reviewed_at_ms);
  const mode: ReviewMode = opts.mode === 'choice' ? 'choice' : 'flashcard';

  await db
    .prepare(
      `UPDATE cards SET
        fsrs_state = ?,
        stability = ?,
        difficulty = ?,
        elapsed_days = ?,
        scheduled_days = ?,
        learning_steps = ?,
        reps = ?,
        lapses = ?,
        last_reviewed = ?,
        next_due = ?,
        times_reviewed = ?,
        last_rating = ?,
        updated_at = ?
      WHERE id = ?`,
    )
    .bind(
      updated.fsrs_state,
      updated.stability,
      updated.difficulty,
      updated.elapsed_days,
      updated.scheduled_days,
      updated.learning_steps,
      updated.reps,
      updated.lapses,
      updated.last_reviewed,
      updated.next_due,
      updated.times_reviewed,
      updated.last_rating,
      updated.updated_at,
      found.id,
    )
    .run();

  await db
    .prepare(
      `INSERT INTO reviews (user_id, card_id, client_review_id, rating, mode, reviewed_at, stability, difficulty)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .bind(
      userId,
      found.id,
      opts.clientReviewId || null,
      rating,
      mode,
      check.reviewed_at_iso,
      updated.stability,
      updated.difficulty,
    )
    .run();

  return { status: 'applied', card: updated };
}

export function tagSummaries(cards: CardRecord[], nowMs = Date.now()): TagSummary[] {
  return computeTagSummaries(cards, nowMs);
}

export async function renameTag(
  db: D1Database,
  userId: number,
  oldNameRaw: string,
  newNameRaw: string,
): Promise<{ affectedCards: number; from: string; to: string }> {
  const from = normalizeTags([oldNameRaw])[0];
  const to = normalizeTags([newNameRaw])[0];
  if (!from || !to) throw new Error('Both old and new tag names must be non-empty');
  if (from === to) return { affectedCards: 0, from, to };

  const oldTag = await db
    .prepare('SELECT id FROM tags WHERE user_id = ? AND name = ?')
    .bind(userId, from)
    .first<{ id: number }>();
  if (!oldTag) return { affectedCards: 0, from, to };

  await db
    .prepare('INSERT OR IGNORE INTO tags (user_id, name) VALUES (?, ?)')
    .bind(userId, to)
    .run();
  const newTag = await db
    .prepare('SELECT id FROM tags WHERE user_id = ? AND name = ?')
    .bind(userId, to)
    .first<{ id: number }>();
  if (!newTag) throw new Error('Failed to create destination tag');

  const { results: linked } = await db
    .prepare('SELECT card_id FROM card_tags WHERE tag_id = ?')
    .bind(oldTag.id)
    .all<{ card_id: number }>();

  const now = new Date().toISOString();
  for (const row of linked) {
    await db
      .prepare('INSERT OR IGNORE INTO card_tags (card_id, tag_id) VALUES (?, ?)')
      .bind(row.card_id, newTag.id)
      .run();
    await db.prepare('UPDATE cards SET updated_at = ? WHERE id = ?').bind(now, row.card_id).run();
  }

  await db.prepare('DELETE FROM card_tags WHERE tag_id = ?').bind(oldTag.id).run();
  await db.prepare('DELETE FROM tags WHERE id = ?').bind(oldTag.id).run();

  return { affectedCards: linked.length, from, to };
}

export async function getRecentActivity(
  db: D1Database,
  userId: number,
  days = 90,
): Promise<DailyActivity[]> {
  const since = new Date(Date.now() - days * 86_400_000).toISOString();
  const { results } = await db
    .prepare(
      `SELECT substr(reviewed_at, 1, 10) AS date, COUNT(*) AS count
       FROM reviews
       WHERE user_id = ? AND reviewed_at >= ?
       GROUP BY substr(reviewed_at, 1, 10)
       ORDER BY date ASC`,
    )
    .bind(userId, since)
    .all<DailyActivity>();
  return results;
}

export async function getCardReviews(db: D1Database, userId: number, cardId: number, limit = 15) {
  const { results } = await db
    .prepare(
      `SELECT rating, mode, reviewed_at, stability, difficulty
       FROM reviews
       WHERE user_id = ? AND card_id = ?
       ORDER BY reviewed_at DESC
       LIMIT ?`,
    )
    .bind(userId, cardId, limit)
    .all<{
      rating: string;
      mode: string;
      reviewed_at: string;
      stability: number | null;
      difficulty: number | null;
    }>();
  return results;
}

export async function getStudyStats(db: D1Database, userId: number): Promise<StudyStats> {
  const cards = await getAllActiveCards(db, userId);
  const activity = await getRecentActivity(db, userId, 30);
  return computeStudyStats(cards, activity, Date.now());
}

export async function listApiKeys(db: D1Database, userId: number): Promise<ApiKeyInfo[]> {
  const { results } = await db
    .prepare(
      'SELECT id, name, lookup, created_at, last_used_at FROM api_keys WHERE user_id = ? ORDER BY created_at DESC',
    )
    .bind(userId)
    .all<ApiKeyInfo>();
  return results;
}

export async function processSync(
  db: D1Database,
  userId: number,
  user: UserProfile,
  payload: SyncRequest,
): Promise<SyncResponse> {
  let appliedMutations = 0;
  let appliedReviews = 0;
  let skippedReviews = 0;

  // 1. Apply offline card mutations in core-sorted chronological order
  const mutations: PendingMutation[] = payload.mutations ?? [];
  for (const m of mutations) {
    if (m.type === 'create') {
      await createCard(db, userId, {
        uuid: m.card_uuid,
        front: m.front ?? '',
        back: m.back ?? '',
        context: m.context,
        tags: m.tags,
        flagged: m.flagged,
      });
      appliedMutations++;
    } else if (m.type === 'update') {
      const updated = await updateCard(db, userId, m.card_uuid, {
        front: m.front,
        back: m.back,
        context: m.context,
        tags: m.tags,
        flagged: m.flagged,
      });
      if (updated) appliedMutations++;
    } else if (m.type === 'delete') {
      const deleted = await deleteCard(db, userId, m.card_uuid);
      if (deleted) appliedMutations++;
    }
  }

  // 2. Apply queued offline reviews in chronological order (idempotently via client_review_id)
  const reviews: PendingReview[] = payload.reviews ?? [];
  for (const r of reviews) {
    const outcome = await applyReviewToDb(db, userId, r.card_uuid, r.rating, {
      clientReviewId: r.client_review_id,
      mode: r.mode,
      reviewedAt: r.reviewed_at,
    });
    if (outcome.status === 'applied') {
      appliedReviews++;
    } else {
      skippedReviews++;
    }
  }

  // 3. Return authoritative full snapshot for local IndexedDB cache
  const cards = await getAllActiveCards(db, userId);
  const nowIso = new Date().toISOString();
  const tags = computeTagSummaries(cards, Date.parse(nowIso));
  const activity = await getRecentActivity(db, userId, 90);

  return {
    server_time: nowIso,
    applied_reviews: appliedReviews,
    skipped_reviews: skippedReviews,
    applied_mutations: appliedMutations,
    cards,
    tags,
    activity,
    user,
  };
}
