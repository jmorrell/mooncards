import {
  storeApiEndpoint,
  storeMapHttpError,
  type ApiKeyInfo,
  type CardStyle,
  type ChatRequest,
  type ChatResponse,
  type SyncRequest,
  type SyncResponse,
  type UserProfile,
} from '../../shared/core.js';

export class ApiError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

async function fetchJson<T>(
  endpointName: string,
  param = '',
  body?: unknown,
): Promise<T> {
  const spec = storeApiEndpoint(endpointName, param);
  if (!spec) {
    throw new Error(`Unknown API endpoint: ${endpointName}`);
  }

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), spec.timeout_sec * 1000);
  try {
    const hasBody = body !== undefined;
    const resp = await fetch(`/api/${spec.path}`, {
      method: spec.http_method,
      credentials: 'same-origin',
      signal: controller.signal,
      headers: hasBody ? { 'Content-Type': 'application/json' } : undefined,
      ...(hasBody ? { body: JSON.stringify(body) } : {}),
    });
    const data: unknown = await resp.json().catch(() => ({}));
    if (!resp.ok) {
      const errorField =
        typeof data === 'object' &&
        data !== null &&
        'error' in data &&
        typeof data.error === 'string'
          ? data.error
          : null;
      const mapped = storeMapHttpError(spec.path, resp.status, errorField);
      throw new ApiError(mapped.status ?? resp.status, mapped.message);
    }
    return data as T;
  } finally {
    clearTimeout(timeoutId);
  }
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
  chat: (payload: ChatRequest) => fetchJson<ChatResponse>('chat', '', payload),
  authStatus: () => fetchJson<AuthStatus>('auth_status'),
  setup: (username: string, password: string) =>
    fetchJson<{ ok: boolean; user: UserProfile }>('auth_setup', '', {
      username,
      password,
    }),
  login: (username: string, password: string) =>
    fetchJson<{ ok: boolean; user: UserProfile }>('auth_login', '', {
      username,
      password,
    }),
  logout: () => fetchJson<{ ok: boolean }>('auth_logout', '', {}),
  changePassword: (current_password: string, new_password: string) =>
    fetchJson<{ ok: boolean }>('auth_password', '', {
      current_password,
      new_password,
    }),
  updateProfile: (patch: { card_style?: CardStyle; speech_lang?: string }) =>
    fetchJson<{ user: UserProfile }>('profile', '', patch),
  sync: (payload: SyncRequest) => fetchJson<SyncResponse>('sync', '', payload),
  seedStarterDeck: () =>
    fetchJson<{ created_count: number; skipped_count: number }>(
      'starter_deck',
      '',
      {},
    ),
  listKeys: () => fetchJson<{ keys: ApiKeyInfo[] }>('keys_list'),
  mintKey: (name: string) =>
    fetchJson<MintedKeyResponse>('keys_mint', '', { name }),
  revokeKey: (id: number) =>
    fetchJson<{ ok: boolean }>('keys_revoke', String(id)),
};
