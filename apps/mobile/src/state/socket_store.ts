import { create } from 'zustand';

import { MessagingSocket, ConnectionState } from '../api/socket';
import { tryDecrypt } from '../crypto/conversation_session';
import { outbox } from '../offline/outbox';
import { upsertConversation, upsertMessage, setUnread, maxSeq } from '../db/repo';
import { useAuthStore } from './auth_store';

async function decryptInPlace(msg: import('@messaging/protocol').Message) {
  if (!msg.body_ciphertext) return msg;
  try {
    const pt = await tryDecrypt(msg.conversation_id, msg.body_ciphertext);
    if (pt != null) return { ...msg, body_plaintext: pt };
  } catch (e) {
    console.warn('sync decrypt failed', e);
  }
  return msg;
}

interface SocketState {
  socket: MessagingSocket | null;
  connection: ConnectionState;

  start: () => Promise<void>;
  stop: () => void;
}

export const useSocketStore = create<SocketState>((set, get) => ({
  socket: null,
  connection: 'idle',

  async start() {
    if (get().socket) return;

    const socket = new MessagingSocket({
      getAccessToken: () => useAuthStore.getState().accessToken,
      onConnectionChange: (state) => {
        set({ connection: state });
        if (state === 'open') outbox.flush().catch(() => undefined);
      },
    });

    await socket.connect();

    const userId = useAuthStore.getState().user?.id;
    if (!userId) throw new Error('socket.start: no user');

    const ch = socket.userChannel(userId, {
      onSyncInitial: async (payload) => {
        for (const conv of payload.conversations) {
          const unread = payload.unread_counts[conv.id] ?? 0;
          await upsertConversation(conv, unread);
        }
        // Catch up on any missed messages per conversation.
        for (const conv of payload.conversations) {
          try {
            const since = await maxSeq(conv.id);
            const res = await ch.syncSince({ conversation_id: conv.id, since_seq: since });
            for (const m of res.messages) await upsertMessage(await decryptInPlace(m));
          } catch {
            // best-effort
          }
        }
      },

      onInboxNew: async (payload) => {
        try {
          const since = await maxSeq(payload.conversation_id);
          const res = await ch.syncSince({
            conversation_id: payload.conversation_id,
            since_seq: since,
          });
          for (const m of res.messages) await upsertMessage(await decryptInPlace(m));

          const conv = await import('../db/repo').then((m) =>
            m.getConversation(payload.conversation_id),
          );
          if (conv) await setUnread(payload.conversation_id, conv.unreadCount + 1);
        } catch {
          // ignore
        }
      },
    });

    await ch.join();

    outbox.bind(socket);
    set({ socket });
  },

  stop() {
    const s = get().socket;
    if (s) s.disconnect();
    set({ socket: null, connection: 'idle' });
  },
}));
