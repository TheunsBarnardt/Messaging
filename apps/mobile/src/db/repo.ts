import { and, asc, desc, eq, gt } from 'drizzle-orm';

import type { ConversationSummary, Message } from '@messaging/protocol';

import { getDb } from './index';
import { conversations, messages } from './schema';

/**
 * Storage layer between Drizzle and the rest of the app. Keeps the rest of
 * the codebase free of `getDb()` boilerplate.
 */

export async function upsertConversation(c: ConversationSummary, unread = 0) {
  const db = await getDb();
  const row = {
    id: c.id,
    type: c.type,
    name: c.name ?? null,
    avatarUrl: c.avatar_url ?? null,
    lastMessageSeq: c.last_message_seq,
    lastMessageAt: c.last_message_at ? new Date(c.last_message_at) : null,
    unreadCount: unread,
    updatedAt: new Date(),
  };
  await db
    .insert(conversations)
    .values(row)
    .onConflictDoUpdate({ target: conversations.id, set: row });
}

export async function listConversations() {
  const db = await getDb();
  return db.select().from(conversations).orderBy(desc(conversations.lastMessageAt)).all();
}

export async function getConversation(id: string) {
  const db = await getDb();
  return db.select().from(conversations).where(eq(conversations.id, id)).get();
}

export async function setUnread(conversationId: string, unread: number) {
  const db = await getDb();
  await db
    .update(conversations)
    .set({ unreadCount: unread })
    .where(eq(conversations.id, conversationId));
}

// ---------------------------------------------------------------------------
// Messages
// ---------------------------------------------------------------------------

export async function upsertMessage(
  msg: Message,
  sendStatus: 'sending' | 'sent' | 'failed' = 'sent',
) {
  const db = await getDb();
  const row = {
    id: msg.id,
    conversationId: msg.conversation_id,
    senderId: msg.sender_id ?? null,
    seq: msg.seq,
    contentType: msg.content_type,
    bodyPlaintext: msg.body_plaintext ?? null,
    clientMsgId: msg.client_msg_id ?? null,
    insertedAt: new Date(msg.inserted_at),
    editedAt: msg.edited_at ? new Date(msg.edited_at) : null,
    deletedAt: msg.deleted_at ? new Date(msg.deleted_at) : null,
    sendStatus,
  };
  await db.insert(messages).values(row).onConflictDoUpdate({ target: messages.id, set: row });
}

export async function insertOptimisticMessage(input: {
  clientMsgId: string;
  conversationId: string;
  senderId: string;
  body: string;
}) {
  const db = await getDb();
  // Use clientMsgId as id for optimistic rows; it will be replaced once the
  // server returns a real id (we keep the seq -1 sentinel for ordering).
  await db
    .insert(messages)
    .values({
      id: 'opt-' + input.clientMsgId,
      conversationId: input.conversationId,
      senderId: input.senderId,
      seq: 1_000_000_000,
      contentType: 'text',
      bodyPlaintext: input.body,
      clientMsgId: input.clientMsgId,
      insertedAt: new Date(),
      editedAt: null,
      deletedAt: null,
      sendStatus: 'sending',
    })
    .onConflictDoNothing();
}

export async function markMessageSent(clientMsgId: string, msg: Message) {
  const db = await getDb();
  // Remove the optimistic row, insert the real one.
  await db.delete(messages).where(eq(messages.id, 'opt-' + clientMsgId));
  await upsertMessage(msg, 'sent');
}

export async function markMessageFailed(clientMsgId: string) {
  const db = await getDb();
  await db
    .update(messages)
    .set({ sendStatus: 'failed' })
    .where(eq(messages.id, 'opt-' + clientMsgId));
}

export async function listMessages(conversationId: string, limit = 200) {
  const db = await getDb();
  return db
    .select()
    .from(messages)
    .where(eq(messages.conversationId, conversationId))
    .orderBy(asc(messages.seq))
    .limit(limit)
    .all();
}

export async function maxSeq(conversationId: string): Promise<number> {
  const db = await getDb();
  const rows = await db
    .select({ seq: messages.seq })
    .from(messages)
    .where(and(eq(messages.conversationId, conversationId), gt(messages.seq, 0)))
    .orderBy(desc(messages.seq))
    .limit(1)
    .all();
  return rows[0]?.seq ?? 0;
}
