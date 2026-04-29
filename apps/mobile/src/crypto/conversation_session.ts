/**
 * Per-conversation crypto session: holds the symmetric key for a conversation
 * and handles the "do we have one yet?" dance.
 *
 * On first interaction with a conversation:
 *   1. Try to fetch a wrapped key for me from the server.
 *   2. If found, unwrap with my identity secret + the sender's identity public.
 *   3. If not found AND I'm a member who can write — generate a fresh key,
 *      wrap it for every member (including me), upload.
 *   4. Cache the key in-memory for subsequent send/receive.
 *
 * Limitations: no rekey on member change. New members rely on an existing
 * member to wrap the current key for them on next interaction.
 */
import { getApiClient } from '../state/auth_store';
import {
  base64ToBytes,
  decryptBody,
  encryptBody,
  ensureIdentityKey,
  generateConversationKey,
  unwrapConversationKey,
  wrapConversationKey,
} from './index';

const cache = new Map<string, Uint8Array>();
const inflight = new Map<string, Promise<Uint8Array | null>>();

/**
 * Returns the conversation key for `conversationId`, doing whatever
 * server round-trips are needed. Caches in-memory for the app lifetime.
 *
 * Returns `null` if we genuinely cannot establish a key (e.g. no other
 * member has a registered identity key yet).
 */
export async function getConversationKey(conversationId: string): Promise<Uint8Array | null> {
  const cached = cache.get(conversationId);
  if (cached) return cached;

  const existing = inflight.get(conversationId);
  if (existing) return existing;

  const p = establishConversationKey(conversationId).finally(() => {
    inflight.delete(conversationId);
  });
  inflight.set(conversationId, p);
  return p;
}

async function establishConversationKey(conversationId: string): Promise<Uint8Array | null> {
  const me = await ensureIdentityKey();
  const client = getApiClient();

  // Try to unwrap an existing key first.
  try {
    const myKeys = await client.getMyWrappedKeys(conversationId);
    if (myKeys.keys.length > 0) {
      const sorted = [...myKeys.keys].sort((a, b) => b.key_version - a.key_version);
      const latest = sorted[0]!;

      const senderId = latest.sender_id;
      if (!senderId) {
        // Self-wrapped key — sender pubkey is our own.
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
    // ignore — fall through to creation
  }

  // No usable key — generate one and wrap for every member who has an
  // identity key registered. Any member without a key gets one when they
  // next come online and we re-wrap.
  const missing = await client.getMissingKeyRecipients(conversationId, 1).catch(() => null);

  if (!missing) return null;

  const lookup = await client
    .lookupIdentityKeys(missing.missing)
    .catch(() => ({ keys: {} as Record<string, string> }));

  const recipients = Object.entries(lookup.keys);
  if (recipients.length === 0) {
    // Nobody (not even us) has a key registered yet — defer.
    return null;
  }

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
  if (!k) return null;
  return encryptBody(body, k);
}

export async function tryDecrypt(
  conversationId: string,
  ciphertextB64: string,
): Promise<string | null> {
  const k = await getConversationKey(conversationId);
  if (!k) return null;
  return decryptBody(ciphertextB64, k);
}

/** Reset the in-memory cache (used on sign-out). */
export function clearConversationKeyCache() {
  cache.clear();
  inflight.clear();
}
