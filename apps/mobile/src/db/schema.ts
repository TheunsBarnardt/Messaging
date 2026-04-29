import { sqliteTable, text, integer, primaryKey, index } from 'drizzle-orm/sqlite-core';

export const conversations = sqliteTable('conversations', {
  id: text('id').primaryKey(),
  type: text('type', { enum: ['direct', 'group'] }).notNull(),
  name: text('name'),
  avatarUrl: text('avatar_url'),
  lastMessageSeq: integer('last_message_seq').notNull().default(0),
  lastMessageAt: integer('last_message_at', { mode: 'timestamp_ms' }),
  unreadCount: integer('unread_count').notNull().default(0),
  updatedAt: integer('updated_at', { mode: 'timestamp_ms' }).notNull(),
});

export const messages = sqliteTable(
  'messages',
  {
    id: text('id').primaryKey(),
    conversationId: text('conversation_id').notNull(),
    senderId: text('sender_id'),
    seq: integer('seq').notNull(),
    contentType: text('content_type').notNull().default('text'),
    bodyPlaintext: text('body_plaintext'),
    clientMsgId: text('client_msg_id'),
    insertedAt: integer('inserted_at', { mode: 'timestamp_ms' }).notNull(),
    editedAt: integer('edited_at', { mode: 'timestamp_ms' }),
    deletedAt: integer('deleted_at', { mode: 'timestamp_ms' }),
    /** 'sending' | 'sent' | 'failed' — drives UI status tick */
    sendStatus: text('send_status').notNull().default('sent'),
    /** Set when the server returned a different message for our client_msg_id. */
    mergedAt: integer('merged_at', { mode: 'timestamp_ms' }),
    /** Server-side media asset id, if this message has an attachment. */
    mediaId: text('media_id'),
  },
  (t) => ({
    convSeqIdx: index('messages_conv_seq_idx').on(t.conversationId, t.seq),
  }),
);

/**
 * Local cache of conversation members. Reflects the server projection of
 * `conversation_members` and is updated by `member:added/removed/left` events
 * and by `GET /api/v1/groups/:id` responses.
 */
export const conversationMembers = sqliteTable(
  'conversation_members',
  {
    conversationId: text('conversation_id').notNull(),
    userId: text('user_id').notNull(),
    role: text('role', { enum: ['owner', 'admin', 'member'] })
      .notNull()
      .default('member'),
    joinedAt: integer('joined_at', { mode: 'timestamp_ms' }).notNull(),
    lastReadSeq: integer('last_read_seq').notNull().default(0),
  },
  (t) => ({
    pk: primaryKey({ columns: [t.conversationId, t.userId] }),
  }),
);

/**
 * Outgoing messages awaiting a server ack. Cleared on success; retried on
 * reconnect with exponential backoff.
 */
export const outboundQueue = sqliteTable('outbound_queue', {
  clientMsgId: text('client_msg_id').primaryKey(),
  conversationId: text('conversation_id').notNull(),
  body: text('body').notNull(),
  contentType: text('content_type').notNull().default('text'),
  attempts: integer('attempts').notNull().default(0),
  nextRetryAt: integer('next_retry_at', { mode: 'timestamp_ms' }).notNull(),
  createdAt: integer('created_at', { mode: 'timestamp_ms' }).notNull(),
  lastError: text('last_error'),
});

/**
 * Per-conversation read-cursor tracked locally for fast UI updates between
 * sync round-trips.
 */
export const readCursors = sqliteTable(
  'read_cursors',
  {
    conversationId: text('conversation_id').notNull(),
    userId: text('user_id').notNull(),
    seq: integer('seq').notNull(),
  },
  (t) => ({
    pk: primaryKey({ columns: [t.conversationId, t.userId] }),
  }),
);
