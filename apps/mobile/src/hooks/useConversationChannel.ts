import { useEffect, useRef, useState } from 'react';

import type { ConversationChannelHandle } from '../api/socket';
import { tryDecrypt } from '../crypto/conversation_session';
import { upsertMessage, upsertMember, removeMember } from '../db/repo';
import { useSocketStore } from '../state/socket_store';

/**
 * Joins the given conversation channel for the lifetime of the calling
 * component. Auto-syncs incoming `message:new` and member events into the
 * local DB. Returns the channel handle (for sending) plus a `joined` flag.
 *
 * The hook DOES NOT call `start()` on the socket — it expects the socket
 * store to already be connected (App.tsx kicks this off on auth).
 */
export function useConversationChannel(conversationId: string) {
  const socket = useSocketStore((s) => s.socket);
  const [joined, setJoined] = useState(false);
  const handleRef = useRef<ConversationChannelHandle | null>(null);

  useEffect(() => {
    if (!socket) return;

    let cancelled = false;
    const handle = socket.conversationChannel(conversationId, {
      onMessageNew: async (msg) => {
        // Decrypt body_ciphertext if present and we have a conversation key.
        let bodyPlaintext = msg.body_plaintext ?? null;
        if (msg.body_ciphertext) {
          try {
            const decrypted = await tryDecrypt(conversationId, msg.body_ciphertext);
            if (decrypted != null) bodyPlaintext = decrypted;
          } catch (e) {
            console.warn('decrypt failed for message', msg.id, e);
          }
        }

        upsertMessage({ ...msg, body_plaintext: bodyPlaintext }).catch((e) =>
          console.warn('upsertMessage', e),
        );
      },
      onMember: (payload, kind) => {
        const p = payload as { user_id?: string };
        if (!p.user_id) return;
        if (kind === 'added') upsertMember(conversationId, p.user_id, 'member');
        else removeMember(conversationId, p.user_id);
      },
    });

    handle
      .join()
      .then(() => {
        if (!cancelled) {
          handleRef.current = handle;
          setJoined(true);
        }
      })
      .catch((e) => {
        console.warn('conversation channel join failed', e);
      });

    return () => {
      cancelled = true;
      handle.leave();
      handleRef.current = null;
      setJoined(false);
    };
  }, [conversationId, socket]);

  return { handle: handleRef.current, joined } as const;
}
