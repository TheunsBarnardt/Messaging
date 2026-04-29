'use client';

import { create } from 'zustand';
import { persist, createJSONStorage } from 'zustand/middleware';

import type { User } from '@messaging/protocol';

import { ApiClient } from './api';

interface AuthState {
  accessToken: string | null;
  refreshToken: string | null;
  user: User | null;
  hydrated: boolean;
  setSession: (s: { accessToken: string; refreshToken: string; user: User }) => void;
  setUser: (u: User) => void;
  setHydrated: () => void;
  clear: () => Promise<void>;
}

export const useAuthStore = create<AuthState>()(
  persist(
    (set) => ({
      accessToken: null,
      refreshToken: null,
      user: null,
      hydrated: false,
      setSession: ({ accessToken, refreshToken, user }) => set({ accessToken, refreshToken, user }),
      setUser: (user) => set({ user }),
      setHydrated: () => set({ hydrated: true }),
      clear: async () => {
        set({ accessToken: null, refreshToken: null, user: null });
      },
    }),
    {
      name: 'messaging.auth',
      storage: createJSONStorage(() =>
        typeof window !== 'undefined' ? localStorage : ({} as Storage),
      ),
      onRehydrateStorage: () => (state) => state?.setHydrated(),
    },
  ),
);

let _client: ApiClient | null = null;

export function getApiClient(): ApiClient {
  if (_client) return _client;
  _client = new ApiClient({
    getAccessToken: () => useAuthStore.getState().accessToken,
    refresh: async () => {
      const rt = useAuthStore.getState().refreshToken;
      if (!rt) return null;
      try {
        const fresh = new ApiClient();
        const res = await fresh.refreshToken(rt);
        useAuthStore.setState({ accessToken: res.access_token });
        return res.access_token;
      } catch {
        await useAuthStore.getState().clear();
        return null;
      }
    },
  });
  return _client;
}
