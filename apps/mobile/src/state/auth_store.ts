import { create } from 'zustand';
import type { SessionResponse, User } from '@messaging/protocol';

import { ApiClient } from '../api/client';
import {
  StoredSession,
  clearSession,
  loadSession,
  patchAccessToken,
  saveSession,
} from './secure_storage';

export type AuthStatus = 'unknown' | 'unauthenticated' | 'authenticated';

interface AuthState {
  status: AuthStatus;
  user: User | null;
  accessToken: string | null;
  refreshToken: string | null;

  init: () => Promise<void>;
  setSession: (s: SessionResponse) => Promise<void>;
  clear: () => Promise<void>;

  /** Used by ApiClient — returns a fresh access token, refreshing if needed. */
  getAccessToken: () => string | null;
  refresh: () => Promise<string | null>;
}

export const useAuthStore = create<AuthState>((set, get) => ({
  status: 'unknown',
  user: null,
  accessToken: null,
  refreshToken: null,

  async init() {
    const stored = await loadSession();
    if (stored) {
      set({
        status: 'authenticated',
        user: stored.user,
        accessToken: stored.accessToken,
        refreshToken: stored.refreshToken,
      });
    } else {
      set({ status: 'unauthenticated' });
    }
  },

  async setSession(s) {
    const stored: StoredSession = {
      accessToken: s.access_token,
      refreshToken: s.refresh_token,
      accessExpiresAt: s.access_expires_at,
      refreshExpiresAt: s.refresh_expires_at,
      user: s.user,
    };

    await saveSession(stored);

    set({
      status: 'authenticated',
      user: s.user,
      accessToken: s.access_token,
      refreshToken: s.refresh_token,
    });
  },

  async clear() {
    await clearSession();
    set({
      status: 'unauthenticated',
      user: null,
      accessToken: null,
      refreshToken: null,
    });
  },

  getAccessToken() {
    return get().accessToken;
  },

  async refresh() {
    const { refreshToken } = get();
    if (!refreshToken) return null;

    // Build a fresh client without auth so we don't recurse on 401.
    const bare = new ApiClient();
    try {
      const res = await bare.refreshToken(refreshToken);
      await patchAccessToken(res.access_token, res.access_expires_at ?? null);
      set({ accessToken: res.access_token });
      return res.access_token;
    } catch {
      await get().clear();
      return null;
    }
  },
}));

/**
 * Returns a singleton ApiClient wired to the auth store. Recreates only when
 * the auth store identity changes (it doesn't, in practice).
 */
let cachedClient: ApiClient | null = null;

export function getApiClient(): ApiClient {
  if (cachedClient) return cachedClient;

  cachedClient = new ApiClient({
    getAccessToken: () => useAuthStore.getState().accessToken,
    refresh: () => useAuthStore.getState().refresh(),
  });

  return cachedClient;
}
