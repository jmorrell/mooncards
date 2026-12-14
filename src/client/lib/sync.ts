import {
  fsrsRate,
  normalizeContext,
  normalizeTags,
  syncApplyMutation,
  syncReconcile,
  syncReplayPending,
  type CardRecord,
  type DailyActivity,
  type PendingMutation,
  type PendingReview,
  type RatingName,
  type ReviewMode,
  type UserProfile,
} from '../../shared/core.js';
import { api, ApiError } from './api.js';
import {
  deleteLocalCard,
  enqueuePendingMutation,
  enqueuePendingReview,
  getAllLocalCards,
  getOfflineMeta,
  getPendingMutations,
  getPendingReviews,
  putLocalCard,
  removePendingMutations,
  removePendingReviews,
  replaceAllLocalCards,
  setMeta,
} from './db.js';

export interface LocalSnapshot {
  cards: CardRecord[];
  activity: DailyActivity[];
  user: UserProfile | null;
  lastSyncedAt: string | null;
  pendingCount: number;
}

export async function loadLocalSnapshot(): Promise<LocalSnapshot> {
  const [cards, reviews, mutations, meta] = await Promise.all([
    getAllLocalCards(),
    getPendingReviews(),
    getPendingMutations(),
    getOfflineMeta(),
  ]);
  return {
    cards,
    activity: meta.activity,
    user: meta.user,
    lastSyncedAt: meta.lastSyncedAt,
    pendingCount: reviews.length + mutations.length,
  };
}

let activeSyncPromise: Promise<LocalSnapshot> | null = null;

export async function syncWithServer(fresh = false): Promise<LocalSnapshot> {
  // A sync started before a chat mutation may have an older snapshot.
  if (fresh && activeSyncPromise) await activeSyncPromise.catch(() => {});
  if (activeSyncPromise) return activeSyncPromise;

  activeSyncPromise = (async () => {
    const [reviews, mutations] = await Promise.all([
      getPendingReviews(),
      getPendingMutations(),
    ]);

    const res = await api.sync({ reviews, mutations });

    const sentReviewIds = reviews.map((r) => r.client_review_id);
    const sentMutationIds = mutations.map((m) => m.id);

    // Remove only the exact items we successfully transmitted.
    await Promise.all([
      removePendingReviews(sentReviewIds),
      removePendingMutations(sentMutationIds),
    ]);

    // Reconcile server state with anything queued while sync was in flight.
    const [remainingReviews, remainingMutations] = await Promise.all([
      getPendingReviews(),
      getPendingMutations(),
    ]);
    const reconciled = syncReconcile(
      res.cards,
      sentMutationIds,
      sentReviewIds,
      remainingMutations,
      remainingReviews,
      Date.now(),
    );
    await replaceAllLocalCards(reconciled.cards);
    await Promise.all([
      setMeta('lastSyncedAt', res.server_time),
      setMeta('user', res.user),
      setMeta('activity', res.activity),
      setMeta('authenticated', true),
    ]);

    return loadLocalSnapshot();
  })();

  try {
    return await activeSyncPromise;
  } catch (err) {
    if (err instanceof ApiError && err.status === 401) {
      await setMeta('authenticated', false);
    }
    throw err;
  } finally {
    activeSyncPromise = null;
  }
}

interface LocalCardInput {
  front: string;
  back: string;
  tags: string[] | string;
  context?: string | null;
  flagged?: boolean;
}

function normalizeTagInput(tags: string[] | string): string[] {
  if (Array.isArray(tags)) return normalizeTags(tags);
  return normalizeTags(tags.split(','));
}

export function replayPendingChanges(
  cards: CardRecord[],
  mutations: PendingMutation[],
  reviews: PendingReview[],
): CardRecord[] {
  return syncReplayPending(cards, mutations, reviews, Date.now());
}

export async function rateCardOfflineFirst(
  card: CardRecord,
  rating: RatingName,
  mode: ReviewMode = 'flashcard',
): Promise<CardRecord> {
  const nowMs = Date.now();
  const reviewedAt = new Date(nowMs).toISOString();
  const updated = fsrsRate(card, rating, nowMs);
  const review: PendingReview = {
    client_review_id: crypto.randomUUID(),
    card_uuid: card.uuid,
    rating,
    mode,
    reviewed_at: reviewedAt,
  };
  await Promise.all([putLocalCard(updated), enqueuePendingReview(review)]);
  return updated;
}

export async function createCardOfflineFirst(input: LocalCardInput): Promise<CardRecord> {
  const uuid = crypto.randomUUID();
  const now = new Date().toISOString();
  const mutation: PendingMutation = {
    id: crypto.randomUUID(),
    type: 'create',
    card_uuid: uuid,
    front: input.front,
    back: input.back,
    context: normalizeContext(input.context),
    tags: normalizeTagInput(input.tags),
    flagged: input.flagged ?? false,
    timestamp: now,
  };
  const card = syncApplyMutation([], mutation)[0];
  const canonicalMutation: PendingMutation = {
    id: mutation.id,
    type: 'create',
    card_uuid: uuid,
    front: card.front,
    back: card.back,
    context: card.context,
    tags: card.tags,
    flagged: card.flagged,
    timestamp: now,
  };
  await Promise.all([putLocalCard(card), enqueuePendingMutation(canonicalMutation)]);
  return card;
}

export async function updateCardOfflineFirst(
  current: CardRecord,
  patch: Partial<LocalCardInput>,
): Promise<CardRecord> {
  const now = new Date().toISOString();
  const mutation: PendingMutation = {
    id: crypto.randomUUID(),
    type: 'update',
    card_uuid: current.uuid,
    ...(patch.front !== undefined ? { front: patch.front } : {}),
    ...(patch.back !== undefined ? { back: patch.back } : {}),
    ...(patch.context !== undefined ? { context: patch.context } : {}),
    ...(patch.tags !== undefined ? { tags: normalizeTagInput(patch.tags) } : {}),
    ...(patch.flagged !== undefined ? { flagged: patch.flagged } : {}),
    timestamp: now,
  };
  const updated = syncApplyMutation([current], mutation)[0];
  const canonicalMutation: PendingMutation = {
    id: mutation.id,
    type: 'update',
    card_uuid: current.uuid,
    ...(patch.front !== undefined ? { front: updated.front } : {}),
    ...(patch.back !== undefined ? { back: updated.back } : {}),
    ...(patch.context !== undefined ? { context: updated.context } : {}),
    ...(patch.tags !== undefined ? { tags: updated.tags } : {}),
    ...(patch.flagged !== undefined ? { flagged: updated.flagged } : {}),
    timestamp: now,
  };
  await Promise.all([putLocalCard(updated), enqueuePendingMutation(canonicalMutation)]);
  return updated;
}

export async function deleteCardOfflineFirst(uuid: string): Promise<void> {
  const mutation: PendingMutation = {
    id: crypto.randomUUID(),
    type: 'delete',
    card_uuid: uuid,
    timestamp: new Date().toISOString(),
  };
  await Promise.all([deleteLocalCard(uuid), enqueuePendingMutation(mutation)]);
}
