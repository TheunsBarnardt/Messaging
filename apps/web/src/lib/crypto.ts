/**
 * Web port of Phase 8 E2E crypto MVP — same wire format as mobile.
 *
 * Identity secret is stored in IndexedDB (a `keys` object store), encrypted
 * at rest by the browser's storage layer. This is weaker than the mobile
 * Keychain/Keystore but matches the web platform's available primitives.
 * A future enhancement is to wrap the secret under a passphrase-derived key
 * (PBKDF2 + WebCrypto) before storing.
 *
 * Wire format identical to mobile:
 *   - identity keypair: X25519 (nacl.box)
 *   - wrap: nonce(24) || crypto_box(convKey, recipientPub, mySec)
 *   - body: nonce(24) || crypto_secretbox(plaintext, convKey)
 */

import nacl from 'tweetnacl';
import naclUtil from 'tweetnacl-util';

import { getDb } from './db';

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

export interface IdentityKeypair {
  publicKey: Uint8Array;
  secretKey: Uint8Array;
}

const KEY_PUBLIC = 'identity.public';
const KEY_SECRET = 'identity.secret';

export async function getStoredIdentityKey(): Promise<IdentityKeypair | null> {
  const db = await getDb();
  const pub = (await db.get('keys', KEY_PUBLIC)) as string | undefined;
  const sec = (await db.get('keys', KEY_SECRET)) as string | undefined;
  if (!pub || !sec) return null;
  return { publicKey: base64ToBytes(pub), secretKey: base64ToBytes(sec) };
}

export async function ensureIdentityKey(
  uploadIdentityKey: (pubB64: string) => Promise<unknown>,
): Promise<IdentityKeypair> {
  const existing = await getStoredIdentityKey();
  if (existing) return existing;

  const kp = nacl.box.keyPair();
  const pubB64 = bytesToBase64(kp.publicKey);
  const secB64 = bytesToBase64(kp.secretKey);

  const db = await getDb();
  await db.put('keys', pubB64, KEY_PUBLIC);
  await db.put('keys', secB64, KEY_SECRET);

  try {
    await uploadIdentityKey(pubB64);
  } catch (e) {
    console.warn('crypto: identity key upload failed', e);
  }

  return kp;
}

export async function clearIdentityKey() {
  const db = await getDb();
  await db.delete('keys', KEY_PUBLIC);
  await db.delete('keys', KEY_SECRET);
}

export function generateConversationKey(): Uint8Array {
  return nacl.randomBytes(nacl.secretbox.keyLength);
}

export function wrapConversationKey(
  convKey: Uint8Array,
  recipientPub: Uint8Array,
  secretKey: Uint8Array,
): string {
  const nonce = nacl.randomBytes(nacl.box.nonceLength);
  const ct = nacl.box(convKey, nonce, recipientPub, secretKey);
  return bytesToBase64(concat(nonce, ct));
}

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

export function encryptBody(plaintext: string, convKey: Uint8Array): string {
  const nonce = nacl.randomBytes(nacl.secretbox.nonceLength);
  const pt = utf8ToBytes(plaintext);
  const ct = nacl.secretbox(pt, nonce, convKey);
  return bytesToBase64(concat(nonce, ct));
}

export function decryptBody(ciphertextB64: string, convKey: Uint8Array): string | null {
  const blob = base64ToBytes(ciphertextB64);
  if (blob.length < nacl.secretbox.nonceLength + nacl.secretbox.overheadLength) return null;
  const nonce = blob.slice(0, nacl.secretbox.nonceLength);
  const ct = blob.slice(nacl.secretbox.nonceLength);
  const pt = nacl.secretbox.open(ct, nonce, convKey);
  return pt ? bytesToUtf8(pt) : null;
}

function concat(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
}
