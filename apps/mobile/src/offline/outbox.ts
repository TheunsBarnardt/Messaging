import { eq } from 'drizzle-orm';

import { getDb } from '../db';
import { outboundQueue } from '../db/schema';
import { insertOptimisticMessage, markMessageFailed, markMessageSent } from '../db/repo';
import { tryEncrypt } from '../crypto/conversation_session';
import type { MessagingSocket } from '../api/socket';
import type { MessageSendAck } from '@messaging/protocol';

const MAX_ATTEMPTS = 8;
/** Backoff schedule, ms — capped at the last entry. */
const BACKOFF = [500, 1500, 3500, 7500, 15500, 31500, 60000, 120000];

export interface EnqueueInput {
  clientMsgId: string;
  conversationId: string;
  senderId: string;
  body: string;
  contentType?: 'text' | 'image' | 'video' | 'audio' | 'file';
}

export class Outbox {
  private socket: MessagingSocket | null = null;
  private flushing = false;
  private timer: ReturnType<typeof setTimeout> | null = null;

  bind(socket: MessagingSocket) {
    this.socket = socket;
  }

  /**
   * Enqueue an outgoing message. Persists an optimistic row for the UI plus
   * a queue entry for retry. Triggers an immediate flush attempt.
   */
  async enqueue(input: EnqueueInput): Promise<void> {
    const db = await getDb();
    const now = new Date();

    await insertOptimisticMessage({
      clientMsgId: input.clientMsgId,
      conversationId: input.conversationId,
      senderId: input.senderId,
      body: input.body,
    });

    await db
      .insert(outboundQueue)
      .values({
        clientMsgId: input.clientMsgId,
        conversationId: input.conversationId,
        body: input.body,
        contentType: input.contentType ?? 'text',
        attempts: 0,
        nextRetryAt: now,
        createdAt: now,
        lastError: null,
      })
      .onConflictDoNothing();

    // Fire-and-forget; ignore errors here, the loop will pick it up.
    this.flush().catch(() => undefined);
  }

  /** Walk the queue and send anything ready. Idempotent + reentrant-safe. */
  async flush(): Promise<void> {
    if (this.flushing || !this.socket) return;
    this.flushing = true;

    try {
      const db = await getDb();
      const rows = await db.select().from(outboundQueue).all();
      const now = Date.now();

      for (const row of rows) {
        if (row.nextRetryAt && row.nextRetryAt.getTime() > now) continue;
        if (row.attempts >= MAX_ATTEMPTS) continue;

        try {
          const ack = await this.send(row.conversationId, row.body, row.clientMsgId);
          await this.handleAck(row.clientMsgId, row.conversationId, ack);
          await db.delete(outboundQueue).where(eq(outboundQueue.clientMsgId, row.clientMsgId));
        } catch (err) {
          const attempts = row.attempts + 1;
          const backoff = BACKOFF[Math.min(attempts - 1, BACKOFF.length - 1)];
          await db
            .update(outboundQueue)
            .set({
              attempts,
              nextRetryAt: new Date(Date.now() + backoff),
              lastError: String((err as Error)?.message ?? err),
            })
            .where(eq(outboundQueue.clientMsgId, row.clientMsgId));

          if (attempts >= MAX_ATTEMPTS) {
            await markMessageFailed(row.clientMsgId);
          }
        }
      }
    } finally {
      this.flushing = false;
      this.scheduleNext();
    }
  }

  private async send(conversationId: string, body: string, clientMsgId: string) {
    if (!this.socket) throw new Error('socket unavailable');

    const ch = this.socket.conversationChannel(conversationId, {});
    await ch.join();

    try {
      // Try to encrypt under the conversation key. If we can't establish
      // one yet (e.g. peer hasn't registered an identity key), fall back
      // to plaintext — the server still accepts it during the migration.
      const ciphertext = await tryEncrypt(conversationId, body);

      return await ch.sendMessage(
        ciphertext
          ? {
              body_ciphertext: ciphertext,
              client_msg_id: clientMsgId,
              content_type: 'text',
            }
          : {
              body,
              client_msg_id: clientMsgId,
              content_type: 'text',
            },
      );
    } finally {
      ch.leave();
    }
  }

  private async handleAck(clientMsgId: string, conversationId: string, ack: MessageSendAck) {
    await markMessageSent(clientMsgId, {
      id: ack.server_msg_id,
      conversation_id: conversationId,
      sender_id: null,
      seq: ack.seq,
      content_type: 'text',
      body_plaintext: null,
      client_msg_id: clientMsgId,
      inserted_at: new Date().toISOString(),
      edited_at: null,
      deleted_at: null,
    });
  }

  /** Schedule the next flush at the earliest queued nextRetryAt. */
  private async scheduleNext() {
    if (this.timer) clearTimeout(this.timer);

    const db = await getDb();
    const rows = await db.select().from(outboundQueue).all();
    if (rows.length === 0) return;

    const earliest = rows.reduce(
      (min, r) => (r.nextRetryAt && r.nextRetryAt < min ? r.nextRetryAt : min),
      new Date(Date.now() + 60_000),
    );

    const delay = Math.max(250, earliest.getTime() - Date.now());
    this.timer = setTimeout(() => this.flush().catch(() => undefined), delay);
  }
}

export const outbox = new Outbox();
