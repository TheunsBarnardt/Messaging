import { open } from '@op-engineering/op-sqlite';
import { drizzle } from 'drizzle-orm/op-sqlite';

import { loadOrCreateDbKey } from '../state/secure_storage';
import * as schema from './schema';

let _db: ReturnType<typeof drizzle> | null = null;
let _raw: ReturnType<typeof open> | null = null;

const DB_NAME = 'cpf_messenger.db';

/**
 * Returns the Drizzle DB. On first call:
 *   - opens the SQLCipher database (key from SecureStore)
 *   - applies pragmas
 *   - runs schema migrations (manual SQL — Drizzle Kit migrations are
 *     not run on the device)
 */
export async function getDb() {
  if (_db) return _db;

  const key = await loadOrCreateDbKey();

  _raw = open({
    name: DB_NAME,
    encryptionKey: key,
  });

  // SQLCipher uses encrypted-by-default; turn on WAL for better concurrent reads.
  await _raw.execute('PRAGMA journal_mode = WAL;');
  await _raw.execute('PRAGMA synchronous = NORMAL;');
  await _raw.execute('PRAGMA foreign_keys = ON;');

  await runMigrations(_raw);

  _db = drizzle(_raw, { schema, logger: __DEV__ });
  return _db;
}

export function rawDb() {
  if (!_raw) throw new Error('DB not initialised — call getDb() first');
  return _raw;
}

export async function closeDb() {
  if (_raw) {
    _raw.close();
    _raw = null;
    _db = null;
  }
}

async function runMigrations(db: NonNullable<typeof _raw>) {
  await db.execute(`
    CREATE TABLE IF NOT EXISTS conversations (
      id TEXT PRIMARY KEY,
      type TEXT NOT NULL,
      name TEXT,
      avatar_url TEXT,
      last_message_seq INTEGER NOT NULL DEFAULT 0,
      last_message_at INTEGER,
      unread_count INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );
  `);

  await db.execute(`
    CREATE TABLE IF NOT EXISTS messages (
      id TEXT PRIMARY KEY,
      conversation_id TEXT NOT NULL,
      sender_id TEXT,
      seq INTEGER NOT NULL,
      content_type TEXT NOT NULL DEFAULT 'text',
      body_plaintext TEXT,
      client_msg_id TEXT,
      inserted_at INTEGER NOT NULL,
      edited_at INTEGER,
      deleted_at INTEGER,
      send_status TEXT NOT NULL DEFAULT 'sent',
      merged_at INTEGER,
      media_id TEXT
    );
  `);

  // Idempotent column-adds for installs that ran an earlier migration.
  try {
    await db.execute(`ALTER TABLE messages ADD COLUMN merged_at INTEGER`);
  } catch {
    // Column already exists.
  }

  try {
    await db.execute(`ALTER TABLE messages ADD COLUMN media_id TEXT`);
  } catch {
    // Column already exists.
  }

  await db.execute(`
    CREATE INDEX IF NOT EXISTS messages_conv_seq_idx
      ON messages (conversation_id, seq);
  `);

  await db.execute(`
    CREATE TABLE IF NOT EXISTS outbound_queue (
      client_msg_id TEXT PRIMARY KEY,
      conversation_id TEXT NOT NULL,
      body TEXT NOT NULL,
      content_type TEXT NOT NULL DEFAULT 'text',
      attempts INTEGER NOT NULL DEFAULT 0,
      next_retry_at INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      last_error TEXT
    );
  `);

  await db.execute(`
    CREATE TABLE IF NOT EXISTS read_cursors (
      conversation_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      seq INTEGER NOT NULL,
      PRIMARY KEY (conversation_id, user_id)
    );
  `);

  await db.execute(`
    CREATE TABLE IF NOT EXISTS conversation_members (
      conversation_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      role TEXT NOT NULL DEFAULT 'member',
      joined_at INTEGER NOT NULL,
      last_read_seq INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (conversation_id, user_id)
    );
  `);
}
