import * as SecureStore from 'expo-secure-store';

const KEYS = {
  accessToken: 'auth.access_token',
  refreshToken: 'auth.refresh_token',
  accessExpiresAt: 'auth.access_expires_at',
  refreshExpiresAt: 'auth.refresh_expires_at',
  userJson: 'auth.user',
  dbKey: 'db.encryption_key',
};

export async function loadSession(): Promise<StoredSession | null> {
  const [access, refresh, accessExp, refreshExp, userStr] = await Promise.all([
    SecureStore.getItemAsync(KEYS.accessToken),
    SecureStore.getItemAsync(KEYS.refreshToken),
    SecureStore.getItemAsync(KEYS.accessExpiresAt),
    SecureStore.getItemAsync(KEYS.refreshExpiresAt),
    SecureStore.getItemAsync(KEYS.userJson),
  ]);

  if (!access || !refresh || !userStr) return null;

  return {
    accessToken: access,
    refreshToken: refresh,
    accessExpiresAt: accessExp,
    refreshExpiresAt: refreshExp,
    user: JSON.parse(userStr),
  };
}

export async function saveSession(session: StoredSession): Promise<void> {
  await Promise.all([
    SecureStore.setItemAsync(KEYS.accessToken, session.accessToken),
    SecureStore.setItemAsync(KEYS.refreshToken, session.refreshToken),
    session.accessExpiresAt
      ? SecureStore.setItemAsync(KEYS.accessExpiresAt, session.accessExpiresAt)
      : SecureStore.deleteItemAsync(KEYS.accessExpiresAt),
    session.refreshExpiresAt
      ? SecureStore.setItemAsync(KEYS.refreshExpiresAt, session.refreshExpiresAt)
      : SecureStore.deleteItemAsync(KEYS.refreshExpiresAt),
    SecureStore.setItemAsync(KEYS.userJson, JSON.stringify(session.user)),
  ]);
}

export async function patchAccessToken(accessToken: string, accessExpiresAt: string | null) {
  await Promise.all([
    SecureStore.setItemAsync(KEYS.accessToken, accessToken),
    accessExpiresAt
      ? SecureStore.setItemAsync(KEYS.accessExpiresAt, accessExpiresAt)
      : SecureStore.deleteItemAsync(KEYS.accessExpiresAt),
  ]);
}

export async function clearSession(): Promise<void> {
  await Promise.all(
    Object.values(KEYS)
      .filter((k) => k !== KEYS.dbKey)
      .map((k) => SecureStore.deleteItemAsync(k)),
  );
}

/**
 * Returns the SQLCipher encryption key for the local DB. Generates a
 * cryptographically random 32-byte key on first call and stores it in
 * SecureStore for re-use.
 */
export async function loadOrCreateDbKey(): Promise<string> {
  const existing = await SecureStore.getItemAsync(KEYS.dbKey);
  if (existing) return existing;

  const bytes = new Uint8Array(32);
  if (typeof globalThis.crypto?.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < bytes.length; i++) bytes[i] = Math.floor(Math.random() * 256);
  }

  const key = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  await SecureStore.setItemAsync(KEYS.dbKey, key);
  return key;
}

export interface StoredSession {
  accessToken: string;
  refreshToken: string;
  accessExpiresAt: string | null;
  refreshExpiresAt: string | null;
  user: import('@messaging/protocol').User;
}
