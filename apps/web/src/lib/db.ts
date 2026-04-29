/**
 * IndexedDB layer (via `idb`) — local cache + offline queue.
 *
 * Object stores:
 *   - `keys`           string -> string (identity key material, base64)
 *   - `messages`       keyPath: id; index by [conversation_id, seq]
 *   - `conversations`  keyPath: id
 *   - `outbox`         keyPath: client_msg_id (queued sends)
 *   - `meta`           string -> any (last sync seq, conversation keys cache)
 */

import { openDB, type DBSchema, type IDBPDatabase } from 'idb';

import type { ConversationSummary, Message } from '@messaging/protocol';

interface OutboxEntry {
  client_msg_id: string;
  conversation_id: string;
  body_ciphertext?: string;
  content_type: 'text';
  created_at: number;
  attempts: number;
}

interface CachedMessage extends Message {
  body_plaintext?: string | null;
}

interface Schema extends DBSchema {
  keys: { key: string; value: string };
  messages: {
    key: string;
    value: CachedMessage;
    indexes: { 'by-conv-seq': [string, number] };
  };
  conversations: {
    key: string;
    value: ConversationSummary;
  };
  outbox: {
    key: string;
    value: OutboxEntry;
  };
  meta: {
    key: string;
    value: unknown;
  };
}

let dbPromise: Promise<IDBPDatabase<Schema>> | null = null;

export function getDb(): Promise<IDBPDatabase<Schema>> {
  if (!dbPromise) {
    dbPromise = openDB<Schema>('messaging', 1, {
      upgrade(db) {
        if (!db.objectStoreNames.contains('keys')) db.createObjectStore('keys');
        if (!db.objectStoreNames.contains('messages')) {
          const s = db.createObjectStore('messages', { keyPath: 'id' });
          s.createIndex('by-conv-seq', ['conversation_id', 'seq']);
        }
        if (!db.objectStoreNames.contains('conversations')) {
          db.createObjectStore('conversations', { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains('outbox')) {
          db.createObjectStore('outbox', { keyPath: 'client_msg_id' });
        }
        if (!db.objectStoreNames.contains('meta')) db.createObjectStore('meta');
      },
    });
  }
  return dbPromise;
}

export async function putMessage(msg: CachedMessage) {
  const db = await getDb();
  await db.put('messages', msg);
}

export async function listMessages(conversationId: string, limit = 100): Promise<CachedMessage[]> {
  const db = await getDb();
  const idx = db.transaction('messages').store.index('by-conv-seq');
  const range = IDBKeyRange.bound([conversationId, 0], [conversationId, Number.MAX_SAFE_INTEGER]);
  const out: CachedMessage[] = [];
  let cursor = await idx.openCursor(range, 'prev');
  while (cursor && out.length < limit) {
    out.push(cursor.value as CachedMessage);
    cursor = await cursor.continue();
  }
  return out.reverse();
}

export async function putConversation(c: ConversationSummary) {
  const db = await getDb();
  await db.put('conversations', c);
}

export async function listConversations(): Promise<ConversationSummary[]> {
  const db = await getDb();
  return (await db.getAll('conversations')) as ConversationSummary[];
}

export async function clearAll() {
  const db = await getDb();
  await Promise.all([
    db.clear('keys'),
    db.clear('messages'),
    db.clear('conversations'),
    db.clear('outbox'),
    db.clear('meta'),
  ]);
}

export type { OutboxEntry, CachedMessage };
