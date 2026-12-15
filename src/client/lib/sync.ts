import {
  normalizeTags,
  storeBuildCreateCard,
  storeBuildDeleteCards,
  storeBuildRateCard,
  storeBuildUpdateCard,
  syncReconcile,
  syncReplayPending,
  type CardDraft,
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
  const result = storeBuildRateCard(
    card,
    rating,
    mode,
    crypto.randomUUID(),
    Date.now(),
  );
  await Promise.all([putLocalCard(result.card), enqueuePendingReview(result.review)]);
  return result.card;
}

export async function createCardOfflineFirst(input: LocalCardInput): Promise<CardRecord> {
  const draft: CardDraft = {
    uuid: crypto.randomUUID(),
    front: input.front,
    back: input.back,
    tags: normalizeTagInput(input.tags),
    context: input.context ?? null,
    flagged: input.flagged ?? false,
  };
  const result = storeBuildCreateCard(
    draft,
    crypto.randomUUID(),
    new Date().toISOString(),
  );
  if (!result.ok) throw new Error(result.error);
  await Promise.all([putLocalCard(result.card), enqueuePendingMutation(result.mutation)]);
  return result.card;
}

export async function updateCardOfflineFirst(
  current: CardRecord,
  patch: Partial<LocalCardInput>,
): Promise<CardRecord> {
  const draft: CardDraft = {
    uuid: current.uuid,
    front: patch.front ?? current.front,
    back: patch.back ?? current.back,
    tags: patch.tags !== undefined ? normalizeTagInput(patch.tags) : current.tags,
    context: patch.context !== undefined ? patch.context : current.context,
    flagged: patch.flagged !== undefined ? patch.flagged : current.flagged,
  };
  const result = storeBuildUpdateCard(
    current,
    draft,
    crypto.randomUUID(),
    new Date().toISOString(),
  );
  if (!result.ok) throw new Error(result.error);
  if (!result.changed || !result.card || !result.mutation) return current;
  await Promise.all([
    putLocalCard(result.card),
    enqueuePendingMutation(result.mutation),
  ]);
  return result.card;
}

export async function deleteCardOfflineFirst(uuid: string): Promise<void> {
  const cards = await getAllLocalCards();
  const result = storeBuildDeleteCards(
    cards,
    [uuid],
    [crypto.randomUUID()],
    new Date().toISOString(),
  );
  await Promise.all([
    deleteLocalCard(uuid),
    ...result.mutations.map((mutation) => enqueuePendingMutation(mutation)),
  ]);
}
