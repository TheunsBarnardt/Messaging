/**
 * Web port of the per-conversation crypto session — same protocol as mobile.
 * See apps/mobile/src/crypto/conversation_session.ts.
 */

import { getApiClient, useAuthStore } from './auth_store';
import {
  base64ToBytes,
  decryptBody,
  encryptBody,
  ensureIdentityKey,
  generateConversationKey,
  unwrapConversationKey,
  wrapConversationKey,
} from './crypto';

const cache = new Map<string, Uint8Array>();
const inflight = new Map<string, Promise<Uint8Array | null>>();

async function ensureMyIdentity() {
  return ensureIdentityKey((pub) => getApiClient().uploadIdentityKey(pub));
}

export async function getConversationKey(conversationId: string): Promise<Uint8Array | null> {
  const cached = cache.get(conversationId);
  if (cached) return cached;

  const existing = inflight.get(conversationId);
  if (existing) return existing;

  const p = establish(conversationId).finally(() => inflight.delete(conversationId));
  inflight.set(conversationId, p);
  return p;
}

async function establish(conversationId: string): Promise<Uint8Array | null> {
  const me = await ensureMyIdentity();
  const client = getApiClient();

  try {
    const myKeys = await client.getMyWrappedKeys(conversationId);
    if (myKeys.keys.length > 0) {
      const sorted = [...myKeys.keys].sort((a, b) => b.key_version - a.key_version);
      const latest = sorted[0]!;
      const senderId = latest.sender_id;

      if (!senderId) {
        const k = unwrapConversationKey(latest.wrapped_key, me.publicKey, me.secretKey);
        if (k) {
          cache.set(conversationId, k);
          return k;
        }
      } else {
        const senderKey = await client.getUserIdentityKey(senderId).catch(() => null);
        if (senderKey) {
          const k = unwrapConversationKey(
            latest.wrapped_key,
            base64ToBytes(senderKey.key.identity_public_key),
            me.secretKey,
          );
          if (k) {
            cache.set(conversationId, k);
            return k;
          }
        }
      }
    }
  } catch {
    // fall through
  }

  const missing = await client.getMissingKeyRecipients(conversationId, 1).catch(() => null);
  if (!missing) return null;

  const lookup = await client
    .lookupIdentityKeys(missing.missing)
    .catch(() => ({ keys: {} as Record<string, string> }));

  const recipients = Object.entries(lookup.keys);
  if (recipients.length === 0) return null;

  const convKey = generateConversationKey();
  const entries = recipients.map(([userId, pubB64]) => ({
    recipient_id: userId,
    wrapped_key: wrapConversationKey(convKey, base64ToBytes(pubB64), me.secretKey),
  }));

  await client.postWrappedKeys(conversationId, { key_version: 1, entries });

  cache.set(conversationId, convKey);
  return convKey;
}

export async function tryEncrypt(conversationId: string, body: string): Promise<string | null> {
  const k = await getConversationKey(conversationId);
  return k ? encryptBody(body, k) : null;
}

export async function tryDecrypt(conversationId: string, ct: string): Promise<string | null> {
  const k = await getConversationKey(conversationId);
  return k ? decryptBody(ct, k) : null;
}

export function clearConversationKeyCache() {
  cache.clear();
  inflight.clear();
}

// Re-export so consumers don't need to know which lib file owns auth.
export { useAuthStore };
