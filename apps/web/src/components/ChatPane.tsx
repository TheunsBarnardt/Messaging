'use client';

import { useEffect, useRef, useState } from 'react';

import { useAuthStore } from '@/lib/auth_store';
import { useCallsStore } from '@/lib/calls_store';
import { tryEncrypt, tryDecrypt } from '@/lib/conversation_session';
import { listMessages, putMessage, type CachedMessage } from '@/lib/db';
import type { ConversationChannelHandle } from '@/lib/socket';
import { useSocketStore } from '@/lib/socket_store';

interface Props {
  conversationId: string;
}

export default function ChatPane({ conversationId }: Props) {
  const me = useAuthStore((s) => s.user);
  const socket = useSocketStore((s) => s.socket);
  const messageTick = useSocketStore((s) => s.messageTick);

  const [messages, setMessages] = useState<CachedMessage[]>([]);
  const [draft, setDraft] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const channelRef = useRef<ConversationChannelHandle | null>(null);
  const scrollRef = useRef<HTMLDivElement | null>(null);

  // Load messages from local cache.
  useEffect(() => {
    let cancelled = false;
    (async () => {
      const m = await listMessages(conversationId, 200);
      if (!cancelled) setMessages(m);
    })();
    return () => {
      cancelled = true;
    };
  }, [conversationId, messageTick]);

  // Join the conversation channel.
  useEffect(() => {
    if (!socket) return;
    const ch = socket.conversationChannel(conversationId, {
      onMessageNew: async (msg) => {
        const plaintext = msg.body_ciphertext
          ? await tryDecrypt(conversationId, msg.body_ciphertext)
          : (msg.body_plaintext ?? null);
        await putMessage({ ...msg, body_plaintext: plaintext });
        setMessages((prev) => {
          if (prev.find((p) => p.id === msg.id)) return prev;
          return [...prev, { ...msg, body_plaintext: plaintext }];
        });
      },
    });
    channelRef.current = ch;
    ch.join().catch((err) => setError(`channel join failed: ${String(err)}`));
    return () => {
      ch.leave();
      channelRef.current = null;
    };
  }, [conversationId, socket]);

  // Auto-scroll on new messages.
  useEffect(() => {
    scrollRef.current?.scrollTo({ top: scrollRef.current.scrollHeight });
  }, [messages.length]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!draft.trim() || !channelRef.current) return;
    setBusy(true);
    setError(null);
    try {
      const ct = await tryEncrypt(conversationId, draft.trim());
      const clientMsgId = crypto.randomUUID();
      const req = ct
        ? { client_msg_id: clientMsgId, body_ciphertext: ct, content_type: 'text' as const }
        : { client_msg_id: clientMsgId, body: draft.trim(), content_type: 'text' as const };
      await channelRef.current.sendMessage(req);
      setDraft('');
    } catch (err) {
      setError(String(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <header className="px-6 py-3 bg-brand text-white flex items-center">
        <div className="flex-1">
          <div className="font-medium">Conversation</div>
          <div className="text-xs opacity-75 font-mono">{conversationId.slice(0, 8)}…</div>
        </div>
        <button
          onClick={() => useCallsStore.getState().startOutbound(conversationId, 'audio')}
          className="px-3 py-1 hover:bg-white/10 rounded"
          title="Start audio call"
        >
          📞
        </button>
        <button
          onClick={() => useCallsStore.getState().startOutbound(conversationId, 'video')}
          className="px-3 py-1 hover:bg-white/10 rounded"
          title="Start video call"
        >
          🎥
        </button>
      </header>

      <div ref={scrollRef} className="flex-1 overflow-y-auto px-6 py-4">
        {messages.length === 0 && (
          <p className="text-sm text-gray-500 text-center mt-8">No messages yet. Say hi.</p>
        )}
        {messages.map((m) => {
          const mine = m.sender_id === me?.id;
          return (
            <div
              key={m.id}
              className={`max-w-md mb-2 px-3 py-2 rounded-lg shadow-sm ${
                mine ? 'ml-auto bg-[#dcf8c6]' : 'mr-auto bg-white'
              }`}
            >
              <div className="text-sm whitespace-pre-wrap break-words">
                {m.body_plaintext ?? (m.body_ciphertext ? '🔒 (locked)' : '')}
              </div>
              <div className="text-[10px] text-gray-500 mt-1 text-right">
                {new Date(m.inserted_at).toLocaleTimeString([], {
                  hour: '2-digit',
                  minute: '2-digit',
                })}
              </div>
            </div>
          );
        })}
      </div>

      {error && <div className="px-6 py-2 text-sm text-red-600 bg-red-50">{error}</div>}

      <form onSubmit={send} className="border-t bg-white px-4 py-3 flex gap-2">
        <input
          type="text"
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          placeholder="Type a message"
          className="flex-1 border rounded-full px-4 py-2"
          disabled={busy}
        />
        <button
          type="submit"
          disabled={busy || !draft.trim()}
          className="px-5 py-2 bg-brand text-white rounded-full disabled:opacity-50"
        >
          Send
        </button>
      </form>
    </>
  );
}
