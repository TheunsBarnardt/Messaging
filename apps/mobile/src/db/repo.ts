import { and, asc, desc, eq, gt } from 'drizzle-orm';

import type { ConversationSummary, Member, Message } from '@messaging/protocol';

import { getDb } from './index';
import { conversationMembers, conversations, messages } from './schema';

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
    mediaId: msg.media_id ?? null,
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

  // If the server returned a different body for this client_msg_id, the
  // message was already sent from another device — flag the merge.
  const optimistic = await db
    .select({ body: messages.bodyPlaintext })
    .from(messages)
    .where(eq(messages.id, 'opt-' + clientMsgId))
    .get();

  const merged =
    optimistic &&
    msg.body_plaintext != null &&
    optimistic.body != null &&
    optimistic.body !== msg.body_plaintext;

  await db.delete(messages).where(eq(messages.id, 'opt-' + clientMsgId));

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
    sendStatus: 'sent' as const,
    mergedAt: merged ? new Date() : null,
  };

  await db.insert(messages).values(row).onConflictDoUpdate({ target: messages.id, set: row });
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

// ---------------------------------------------------------------------------
// Members
// ---------------------------------------------------------------------------

export async function listMembers(conversationId: string) {
  const db = await getDb();
  return db
    .select()
    .from(conversationMembers)
    .where(eq(conversationMembers.conversationId, conversationId))
    .all();
}

export async function replaceMembers(conversationId: string, members: Member[]) {
  const db = await getDb();
  await db
    .delete(conversationMembers)
    .where(eq(conversationMembers.conversationId, conversationId));

  if (members.length === 0) return;

  await db.insert(conversationMembers).values(
    members.map((m) => ({
      conversationId,
      userId: m.user_id,
      role: m.role,
      joinedAt: new Date(m.joined_at),
      lastReadSeq: m.last_read_seq,
    })),
  );
}

export async function upsertMember(
  conversationId: string,
  userId: string,
  role: 'owner' | 'admin' | 'member' = 'member',
) {
  const db = await getDb();
  const row = {
    conversationId,
    userId,
    role,
    joinedAt: new Date(),
    lastReadSeq: 0,
  };
  await db
    .insert(conversationMembers)
    .values(row)
    .onConflictDoUpdate({
      target: [conversationMembers.conversationId, conversationMembers.userId],
      set: { role },
    });
}

export async function removeMember(conversationId: string, userId: string) {
  const db = await getDb();
  await db
    .delete(conversationMembers)
    .where(
      and(
        eq(conversationMembers.conversationId, conversationId),
        eq(conversationMembers.userId, userId),
      ),
    );
}
