/**
 * Phase 8 E2E crypto MVP — libsodium primitives via tweetnacl.
 *
 * Design (see docs/adr/0003-e2e-encryption-mvp.md):
 *
 *   - Each user has one X25519 identity keypair. Public is registered on
 *     server; private stays in expo-secure-store.
 *   - Each conversation has one symmetric key (random 32 bytes), wrapped
 *     under each member's identity public key (`crypto_box`) and posted to
 *     the server. Server stores opaque blobs.
 *   - Message bodies are encrypted with `crypto_secretbox` (XSalsa20-Poly1305)
 *     under the conversation key. Wire format: `nonce(24) || ciphertext`.
 *
 * Limitations: no forward secrecy, no PCS, no key rotation on member change.
 * MLS lands as a future migration when the Rust toolchain is available.
 */

import 'react-native-get-random-values';
import nacl from 'tweetnacl';
import * as naclUtil from 'tweetnacl-util';

import * as SecureStore from 'expo-secure-store';

import { getApiClient } from '../state/auth_store';

const KEYS = {
  identityPublic: 'crypto.identity.public',
  identitySecret: 'crypto.identity.secret',
} as const;

// -----------------------------------------------------------------------------
// Encoding helpers
// -----------------------------------------------------------------------------

export function bytesToBase64(bytes: Uint8Array): string {
  return naclUtil.encodeBase64(bytes).replace(/=+$/, '');
}

export function base64ToBytes(b64: string): Uint8Array {
  const padded = b64 + '==='.slice(0, (4 - (b64.length % 4)) % 4);
  return naclUtil.decodeBase64(padded);
}

export function utf8ToBytes(s: string): Uint8Array {
  return naclUtil.decodeUTF8(s);
}

export function bytesToUtf8(bytes: Uint8Array): string {
  return naclUtil.encodeUTF8(bytes);
}

// -----------------------------------------------------------------------------
// Identity keypair lifecycle
// -----------------------------------------------------------------------------

export interface IdentityKeypair {
  publicKey: Uint8Array; // 32 bytes
  secretKey: Uint8Array; // 32 bytes
}

/**
 * Returns the user's identity keypair, generating + persisting + uploading
 * to the server on first call. Idempotent — safe to call from app start.
 */
export async function ensureIdentityKey(): Promise<IdentityKeypair> {
  const existingPub = await SecureStore.getItemAsync(KEYS.identityPublic);
  const existingSec = await SecureStore.getItemAsync(KEYS.identitySecret);

  if (existingPub && existingSec) {
    return {
      publicKey: base64ToBytes(existingPub),
      secretKey: base64ToBytes(existingSec),
    };
  }

  const kp = nacl.box.keyPair();
  const pubB64 = bytesToBase64(kp.publicKey);
  const secB64 = bytesToBase64(kp.secretKey);

  await SecureStore.setItemAsync(KEYS.identityPublic, pubB64);
  await SecureStore.setItemAsync(KEYS.identitySecret, secB64);

  // Upload to server. If this fails, the next launch will try again.
  try {
    await getApiClient().uploadIdentityKey(pubB64);
  } catch (e) {
    console.warn('crypto: identity key upload failed', e);
  }

  return kp;
}

export async function getMyIdentityKeypair(): Promise<IdentityKeypair | null> {
  const pub = await SecureStore.getItemAsync(KEYS.identityPublic);
  const sec = await SecureStore.getItemAsync(KEYS.identitySecret);
  if (!pub || !sec) return null;
  return {
    publicKey: base64ToBytes(pub),
    secretKey: base64ToBytes(sec),
  };
}

export async function clearIdentityKey() {
  await SecureStore.deleteItemAsync(KEYS.identityPublic);
  await SecureStore.deleteItemAsync(KEYS.identitySecret);
}

// -----------------------------------------------------------------------------
// Wrap / unwrap a conversation key under a recipient's identity public key
// -----------------------------------------------------------------------------

/**
 * Encrypts `convKey` (32 bytes) for `recipientPub` (32 bytes) using our
 * `secretKey`. Returns base64 of `nonce(24) || ciphertext`.
 */
export function wrapConversationKey(
  convKey: Uint8Array,
  recipientPub: Uint8Array,
  secretKey: Uint8Array,
): string {
  const nonce = nacl.randomBytes(nacl.box.nonceLength);
  const ct = nacl.box(convKey, nonce, recipientPub, secretKey);
  return bytesToBase64(concat(nonce, ct));
}

/**
 * Decrypts a wrapped conversation key produced by `wrapConversationKey`.
 * `senderPub` is the public key of the user who wrapped the key.
 */
export function unwrapConversationKey(
  wrappedB64: string,
  senderPub: Uint8Array,
  secretKey: Uint8Array,
): Uint8Array | null {
  const blob = base64ToBytes(wrappedB64);
  if (blob.length < nacl.box.nonceLength + nacl.box.overheadLength) return null;
  const nonce = blob.slice(0, nacl.box.nonceLength);
  const ct = blob.slice(nacl.box.nonceLength);
  const pt = nacl.box.open(ct, nonce, senderPub, secretKey);
  if (!pt || pt.length !== nacl.secretbox.keyLength) return null;
  return pt;
}

// -----------------------------------------------------------------------------
// Encrypt / decrypt message bodies under the conversation key
// -----------------------------------------------------------------------------

/**
 * Encrypts `plaintext` under `convKey`. Returns base64 of
 * `nonce(24) || ciphertext`. Server stores the bytes opaquely.
 */
export function encryptBody(plaintext: string, convKey: Uint8Array): string {
  const nonce = nacl.randomBytes(nacl.secretbox.nonceLength);
  const pt = utf8ToBytes(plaintext);
  const ct = nacl.secretbox(pt, nonce, convKey);
  return bytesToBase64(concat(nonce, ct));
}

/**
 * Decrypts a body produced by `encryptBody`. Returns null on auth failure.
 */
export function decryptBody(ciphertextB64: string, convKey: Uint8Array): string | null {
  const blob = base64ToBytes(ciphertextB64);
  if (blob.length < nacl.secretbox.nonceLength + nacl.secretbox.overheadLength) return null;
  const nonce = blob.slice(0, nacl.secretbox.nonceLength);
  const ct = blob.slice(nacl.secretbox.nonceLength);
  const pt = nacl.secretbox.open(ct, nonce, convKey);
  return pt ? bytesToUtf8(pt) : null;
}

export function generateConversationKey(): Uint8Array {
  return nacl.randomBytes(nacl.secretbox.keyLength);
}

// -----------------------------------------------------------------------------
// Internal helpers
// -----------------------------------------------------------------------------

function concat(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
}
