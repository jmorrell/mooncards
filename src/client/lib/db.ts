import type {
  CardRecord,
  DailyActivity,
  PendingMutation,
  PendingReview,
  UserProfile,
} from '../../shared/core.js';

const DB_NAME = 'mooncards-offline';
const DB_VERSION = 1;

let dbPromise: Promise<IDBDatabase> | null = null;

function openDb(): Promise<IDBDatabase> {
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains('cards')) {
        db.createObjectStore('cards', { keyPath: 'uuid' });
      }
      if (!db.objectStoreNames.contains('pending_reviews')) {
        db.createObjectStore('pending_reviews', { keyPath: 'client_review_id' });
      }
      if (!db.objectStoreNames.contains('pending_mutations')) {
        db.createObjectStore('pending_mutations', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('meta')) {
        db.createObjectStore('meta', { keyPath: 'key' });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbPromise;
}

function txDone(tx: IDBTransaction): Promise<void> {
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error);
  });
}

function reqPromise<T>(req: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

export async function getAllLocalCards(): Promise<CardRecord[]> {
  const db = await openDb();
  const tx = db.transaction('cards', 'readonly');
  const cards = await reqPromise(tx.objectStore('cards').getAll() as IDBRequest<CardRecord[]>);
  return cards.sort((a, b) => b.created_at.localeCompare(a.created_at));
}

export async function putLocalCard(card: CardRecord): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('cards', 'readwrite');
  tx.objectStore('cards').put(card);
  await txDone(tx);
}

export async function deleteLocalCard(uuid: string): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('cards', 'readwrite');
  tx.objectStore('cards').delete(uuid);
  await txDone(tx);
}

export async function replaceAllLocalCards(cards: CardRecord[]): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('cards', 'readwrite');
  const store = tx.objectStore('cards');
  store.clear();
  for (const card of cards) {
    store.put(card);
  }
  await txDone(tx);
}

export async function getPendingReviews(): Promise<PendingReview[]> {
  const db = await openDb();
  const tx = db.transaction('pending_reviews', 'readonly');
  const items = await reqPromise(
    tx.objectStore('pending_reviews').getAll() as IDBRequest<PendingReview[]>,
  );
  return items.sort((a, b) => a.reviewed_at.localeCompare(b.reviewed_at));
}

export async function enqueuePendingReview(review: PendingReview): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('pending_reviews', 'readwrite');
  tx.objectStore('pending_reviews').put(review);
  await txDone(tx);
}

export async function removePendingReviews(ids: string[]): Promise<void> {
  if (!ids.length) return;
  const db = await openDb();
  const tx = db.transaction('pending_reviews', 'readwrite');
  const store = tx.objectStore('pending_reviews');
  for (const id of ids) store.delete(id);
  await txDone(tx);
}

export async function getPendingMutations(): Promise<PendingMutation[]> {
  const db = await openDb();
  const tx = db.transaction('pending_mutations', 'readonly');
  const items = await reqPromise(
    tx.objectStore('pending_mutations').getAll() as IDBRequest<PendingMutation[]>,
  );
  return items.sort((a, b) => a.timestamp.localeCompare(b.timestamp));
}

export async function enqueuePendingMutation(mutation: PendingMutation): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('pending_mutations', 'readwrite');
  tx.objectStore('pending_mutations').put(mutation);
  await txDone(tx);
}

export async function removePendingMutations(ids: string[]): Promise<void> {
  if (!ids.length) return;
  const db = await openDb();
  const tx = db.transaction('pending_mutations', 'readwrite');
  const store = tx.objectStore('pending_mutations');
  for (const id of ids) store.delete(id);
  await txDone(tx);
}

export interface OfflineMeta {
  lastSyncedAt: string | null;
  user: UserProfile | null;
  activity: DailyActivity[];
  authenticated: boolean;
}

export async function getMeta<T>(key: string): Promise<T | null> {
  const db = await openDb();
  const tx = db.transaction('meta', 'readonly');
  const row = await reqPromise(
    tx.objectStore('meta').get(key) as IDBRequest<{ key: string; value: T } | undefined>,
  );
  return row ? row.value : null;
}

export async function setMeta<T>(key: string, value: T): Promise<void> {
  const db = await openDb();
  const tx = db.transaction('meta', 'readwrite');
  tx.objectStore('meta').put({ key, value });
  await txDone(tx);
}

export async function getOfflineMeta(): Promise<OfflineMeta> {
  const [lastSyncedAt, user, activity, authenticated] = await Promise.all([
    getMeta<string>('lastSyncedAt'),
    getMeta<UserProfile>('user'),
    getMeta<DailyActivity[]>('activity'),
    getMeta<boolean>('authenticated'),
  ]);
  return {
    lastSyncedAt,
    user,
    activity: activity || [],
    authenticated: Boolean(authenticated),
  };
}

export async function clearAllLocalData(): Promise<void> {
  const db = await openDb();
  const tx = db.transaction(['cards', 'pending_reviews', 'pending_mutations', 'meta'], 'readwrite');
  tx.objectStore('cards').clear();
  tx.objectStore('pending_reviews').clear();
  tx.objectStore('pending_mutations').clear();
  tx.objectStore('meta').clear();
  await txDone(tx);
}
