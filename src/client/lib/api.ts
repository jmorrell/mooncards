import type {
  ApiKeyInfo,
  CardStyle,
  ChatRequest,
  ChatResponse,
  SyncRequest,
  SyncResponse,
  UserProfile,
} from '../../shared/core.js';

export class ApiError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

async function fetchJson<T>(url: string, init?: RequestInit): Promise<T> {
  const resp = await fetch(url, {
    credentials: 'same-origin',
    ...init,
    headers: {
      'Content-Type': 'application/json',
      ...(init?.headers || {}),
    },
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    throw new ApiError(resp.status, (data as { error?: string }).error || `HTTP ${resp.status}`);
  }
  return data as T;
}

export interface AuthStatus {
  initialized: boolean;
  authenticated: boolean;
  user: UserProfile | null;
}

export interface MintedKeyResponse {
  api_key: string;
  key: ApiKeyInfo;
}

export const api = {
  chat: (payload: ChatRequest) =>
    fetchJson<ChatResponse>('/api/chat', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  authStatus: () => fetchJson<AuthStatus>('/api/auth/status'),
  setup: (username: string, password: string) =>
    fetchJson<{ ok: boolean; user: UserProfile }>('/api/auth/setup', {
      method: 'POST',
      body: JSON.stringify({ username, password }),
    }),
  login: (username: string, password: string) =>
    fetchJson<{ ok: boolean; user: UserProfile }>('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ username, password }),
    }),
  logout: () =>
    fetchJson<{ ok: boolean }>('/api/auth/logout', {
      method: 'POST',
      body: JSON.stringify({}),
    }),
  changePassword: (current_password: string, new_password: string) =>
    fetchJson<{ ok: boolean }>('/api/auth/password', {
      method: 'POST',
      body: JSON.stringify({ current_password, new_password }),
    }),
  updateProfile: (patch: { card_style?: CardStyle; speech_lang?: string }) =>
    fetchJson<{ user: UserProfile }>('/api/profile', {
      method: 'PATCH',
      body: JSON.stringify(patch),
    }),
  sync: (payload: SyncRequest) =>
    fetchJson<SyncResponse>('/api/sync', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
  seedStarterDeck: () =>
    fetchJson<{ created_count: number; skipped_count: number }>('/api/starter-deck', {
      method: 'POST',
      body: JSON.stringify({}),
    }),
  listKeys: () => fetchJson<{ keys: ApiKeyInfo[] }>('/api/keys'),
  mintKey: (name: string) =>
    fetchJson<MintedKeyResponse>('/api/keys', {
      method: 'POST',
      body: JSON.stringify({ name }),
    }),
  revokeKey: (id: number) =>
    fetchJson<{ ok: boolean }>(`/api/keys/${id}`, {
      method: 'DELETE',
    }),
};
