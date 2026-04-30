'use client';

import { create } from 'zustand';

import type { ConversationSummary, Message, SyncInitial, InboxNew } from '@messaging/protocol';

import { useAuthStore } from './auth_store';
import { useCallsStore } from './calls_store';
import { tryDecrypt } from './conversation_session';
import { listConversations, putConversation, putMessage, type CachedMessage } from './db';
import { MessagingSocket, type ConnectionState, type UserChannelHandle } from './socket';

interface SocketState {
  socket: MessagingSocket | null;
  userCh: UserChannelHandle | null;
  connection: ConnectionState;
  conversations: ConversationSummary[];
  /** Bumped when new messages land — components watching it can re-fetch from IDB. */
  messageTick: number;
  start: () => Promise<void>;
  stop: () => void;
  refreshConversations: () => Promise<void>;
}

async function maxSeqForConversation(conversationId: string): Promise<number> {
  const { listMessages } = await import('./db');
  const msgs = await listMessages(conversationId, 1000);
  return msgs.reduce((m, x) => (x.seq > m ? x.seq : m), 0);
}

async function decryptInPlace(m: Message): Promise<CachedMessage> {
  const plaintext = m.body_ciphertext
    ? await tryDecrypt(m.conversation_id, m.body_ciphertext)
    : (m.body_plaintext ?? null);
  return { ...m, body_plaintext: plaintext };
}

export const useSocketStore = create<SocketState>((set, get) => ({
  socket: null,
  userCh: null,
  connection: 'idle',
  conversations: [],
  messageTick: 0,

  start: async () => {
    if (get().socket) return;

    const sock = new MessagingSocket({
      getAccessToken: () => useAuthStore.getState().accessToken,
      onConnectionChange: (s) => set({ connection: s }),
    });

    await sock.connect();

    const userId = useAuthStore.getState().user?.id;
    if (!userId) return;

    const userCh = sock.userChannel(userId, {
      onSyncInitial: async (p: SyncInitial) => {
        for (const c of p.conversations) await putConversation(c);
        set({ conversations: p.conversations });

        // Catch up on each conversation.
        for (const c of p.conversations) {
          try {
            const since = await maxSeqForConversation(c.id);
            const res = await userCh.syncSince({ conversation_id: c.id, since_seq: since });
            for (const m of res.messages) await putMessage(await decryptInPlace(m));
          } catch {
            // best-effort
          }
        }
        set({ messageTick: get().messageTick + 1 });
      },

      onConversationNew: async (c) => {
        await putConversation(c);
        const existing = get().conversations;
        if (!existing.find((x) => x.id === c.id)) {
          set({ conversations: [c, ...existing] });
        }
      },

      onCallInvite: (p) => {
        useCallsStore.getState().setIncoming(p);
      },
      onCallActive: (p) => {
        useCallsStore.getState().noteActive(p);
      },
      onCallEnded: (p) => {
        useCallsStore.getState().noteEnded(p);
      },

      onInboxNew: async (p: InboxNew) => {
        try {
          const since = await maxSeqForConversation(p.conversation_id);
          const res = await userCh.syncSince({
            conversation_id: p.conversation_id,
            since_seq: since,
          });
          for (const m of res.messages) await putMessage(await decryptInPlace(m));
          set({ messageTick: get().messageTick + 1 });
        } catch {
          // ignore
        }
      },
    });

    await userCh.join();
    set({ socket: sock, userCh });
  },

  stop: () => {
    get().socket?.disconnect();
    set({ socket: null, userCh: null, connection: 'idle' });
  },

  refreshConversations: async () => {
    const conv = await listConversations();
    set({ conversations: conv });
  },
}));
