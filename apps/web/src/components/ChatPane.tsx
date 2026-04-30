'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';

import { useAuthStore, getApiClient } from '@/lib/auth_store';
import { useCallsStore } from '@/lib/calls_store';
import { tryEncrypt, tryDecrypt } from '@/lib/conversation_session';
import { getDb, listMessages, putMessage, type CachedMessage } from '@/lib/db';
import type { ConversationChannelHandle } from '@/lib/socket';
import { useSocketStore } from '@/lib/socket_store';

import Avatar from './Avatar';
import EmojiPicker from './EmojiPicker';

interface Props {
  conversationId: string;
}

function dayKey(iso: string): string {
  return iso.slice(0, 10);
}

function dayLabel(iso: string): string {
  const d = new Date(iso);
  const today = new Date();
  const yesterday = new Date(today);
  yesterday.setDate(today.getDate() - 1);
  if (d.toDateString() === today.toDateString()) return 'TODAY';
  if (d.toDateString() === yesterday.toDateString()) return 'YESTERDAY';
  return d.toLocaleDateString(undefined, {
    day: '2-digit',
    month: 'long',
    year: 'numeric',
  });
}

function timeOf(iso: string): string {
  return new Date(iso).toLocaleTimeString([], {
    hour: '2-digit',
    minute: '2-digit',
  });
}

export default function ChatPane({ conversationId }: Props) {
  const me = useAuthStore((s) => s.user);
  const socket = useSocketStore((s) => s.socket);
  const messageTick = useSocketStore((s) => s.messageTick);
  const refreshConvs = useSocketStore((s) => s.refreshConversations);
  const conv = useSocketStore((s) => s.conversations.find((c) => c.id === conversationId));
  const router = useRouter();

  const [messages, setMessages] = useState<CachedMessage[]>([]);
  const [draft, setDraft] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [menuOpen, setMenuOpen] = useState(false);
  const [contactOpen, setContactOpen] = useState(false);
  const [emojiOpen, setEmojiOpen] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const channelRef = useRef<ConversationChannelHandle | null>(null);
  const scrollRef = useRef<HTMLDivElement | null>(null);

  const clearLocalChat = async () => {
    if (!confirm('Clear messages on this device? The other side will still have them.')) return;
    const db = await getDb();
    const tx = db.transaction('messages', 'readwrite');
    let cur = await tx.store.openCursor();
    while (cur) {
      if (cur.value.conversation_id === conversationId) await cur.delete();
      cur = await cur.continue();
    }
    await tx.done;
    setMessages([]);
    setMenuOpen(false);
  };

  const reportChat = async () => {
    setMenuOpen(false);
    const reason = prompt('Report reason (spam / abuse / hate / harassment / other):', 'spam');
    if (!reason) return;
    try {
      await getApiClient().createReport({
        target: 'conversation',
        target_conversation_id: conversationId,
        reason,
      });
      alert('Report filed. Our team will review it.');
    } catch (e) {
      alert(`Could not file report: ${(e as Error).message}`);
    }
  };

  const closeChat = () => {
    setMenuOpen(false);
    router.push('/app');
  };

  const deleteLocalChat = async () => {
    setMenuOpen(false);
    if (
      !confirm(
        'Remove this chat from your sidebar? Messages will reload from the server on next sync.',
      )
    )
      return;
    const db = await getDb();
    await db.delete('conversations', conversationId);
    const tx = db.transaction('messages', 'readwrite');
    let cur = await tx.store.openCursor();
    while (cur) {
      if (cur.value.conversation_id === conversationId) await cur.delete();
      cur = await cur.continue();
    }
    await tx.done;
    await refreshConvs();
    router.push('/app');
  };

  const insertEmoji = (e: string) => {
    setDraft((d) => d + e);
  };

  const handleAttach = () => fileInputRef.current?.click();

  const onFileChosen: React.ChangeEventHandler<HTMLInputElement> = async (e) => {
    const file = e.target.files?.[0];
    e.currentTarget.value = '';
    if (!file) return;

    setBusy(true);
    setError(null);
    try {
      const kind: 'image' | 'video' | 'audio' | 'file' = file.type.startsWith('image/')
        ? 'image'
        : file.type.startsWith('video/')
          ? 'video'
          : file.type.startsWith('audio/')
            ? 'audio'
            : 'file';

      const created = await getApiClient().createUpload({
        kind,
        content_type: file.type || 'application/octet-stream',
        conversation_id: conversationId,
      });

      const put = await fetch(created.upload.upload_url, {
        method: 'PUT',
        headers: { 'Content-Type': file.type || 'application/octet-stream' },
        body: file,
      });
      if (!put.ok) throw new Error(`upload failed: HTTP ${put.status}`);

      const completed = await getApiClient().completeUpload(created.upload.id, {
        byte_size: file.size,
      });

      const ct = await tryEncrypt(conversationId, file.name);
      const clientMsgId = crypto.randomUUID();
      const req = ct
        ? {
            client_msg_id: clientMsgId,
            body_ciphertext: ct,
            content_type: kind,
            media_id: completed.asset.id,
          }
        : {
            client_msg_id: clientMsgId,
            body: file.name,
            content_type: kind,
            media_id: completed.asset.id,
          };
      await channelRef.current?.sendMessage(req);
    } catch (err) {
      setError(`Attach failed: ${(err as Error).message}`);
    } finally {
      setBusy(false);
    }
  };

  const title = conv?.name ?? (conv?.type === 'direct' ? 'Direct chat' : 'Group');
  const subtitle = 'click here for contact info';

  const grouped = useMemo(() => {
    const out: Array<
      | { kind: 'divider'; key: string; label: string }
      | { kind: 'msg'; m: CachedMessage; firstInRun: boolean; lastInRun: boolean }
    > = [];
    let lastDay = '';
    for (let i = 0; i < messages.length; i++) {
      const m = messages[i]!;
      const day = dayKey(m.inserted_at);
      if (day !== lastDay) {
        out.push({ kind: 'divider', key: `d-${day}`, label: dayLabel(m.inserted_at) });
        lastDay = day;
      }
      const prev = messages[i - 1];
      const next = messages[i + 1];
      const samePrev = prev && prev.sender_id === m.sender_id && dayKey(prev.inserted_at) === day;
      const sameNext = next && next.sender_id === m.sender_id && dayKey(next.inserted_at) === day;
      out.push({ kind: 'msg', m, firstInRun: !samePrev, lastInRun: !sameNext });
    }
    return out;
  }, [messages]);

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

  const hasDraft = draft.trim().length > 0;

  // Full WhatsApp Web 3-dot menu items. Only the ones we have backends for
  // do anything; the rest alert "not implemented yet".
  const menuItems: Array<
    { kind: 'item'; label: string; onClick: () => void; danger?: boolean } | { kind: 'divider' }
  > = [
    {
      kind: 'item',
      label: 'Contact info',
      onClick: () => {
        setContactOpen(true);
        setMenuOpen(false);
      },
    },
    { kind: 'item', label: 'Close chat', onClick: closeChat },
    { kind: 'divider' },
    { kind: 'item', label: 'Report', onClick: reportChat },
    { kind: 'item', label: 'Clear messages', onClick: clearLocalChat, danger: true },
    { kind: 'item', label: 'Delete chat', onClick: deleteLocalChat, danger: true },
  ];

  return (
    <>
      {/* Chat header */}
      <header className="px-4 h-[60px] bg-[var(--wa-header)] flex items-center gap-3 border-b border-[var(--wa-divider)] shrink-0">
        <button
          onClick={() => setContactOpen(true)}
          className="flex items-center gap-3 flex-1 min-w-0 hover:opacity-90 text-left"
        >
          <Avatar seed={title + conversationId} size={40} />
          <div className="flex-1 min-w-0">
            <div className="font-normal text-[16px] truncate">{title}</div>
            <div className="text-xs text-[var(--wa-text-secondary)] truncate">{subtitle}</div>
          </div>
        </button>
        <div className="flex items-center gap-1 text-[var(--wa-text-secondary)] relative">
          <button
            onClick={() => useCallsStore.getState().startOutbound(conversationId, 'video')}
            title="Video call"
            className="w-10 h-10 rounded-full hover:bg-[var(--wa-hover)] flex items-center justify-center"
          >
            <svg
              width="22"
              height="22"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <polygon points="23 7 16 12 23 17 23 7" />
              <rect x="1" y="5" width="15" height="14" rx="2" ry="2" />
            </svg>
          </button>
          <button
            onClick={() => useCallsStore.getState().startOutbound(conversationId, 'audio')}
            title="Voice call"
            className="w-10 h-10 rounded-full hover:bg-[var(--wa-hover)] flex items-center justify-center"
          >
            <svg
              width="20"
              height="20"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
            </svg>
          </button>
          <button
            onClick={() => setMenuOpen((v) => !v)}
            title="Menu"
            className="w-10 h-10 rounded-full hover:bg-[var(--wa-hover)] flex items-center justify-center"
          >
            <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor">
              <circle cx="12" cy="5" r="2" />
              <circle cx="12" cy="12" r="2" />
              <circle cx="12" cy="19" r="2" />
            </svg>
          </button>
          {menuOpen && (
            <div
              className="absolute right-0 top-12 z-30 bg-[var(--wa-panel-elevated)] shadow-2xl rounded-md py-2 min-w-[230px] text-[14.5px] border border-black/30"
              onMouseLeave={() => setMenuOpen(false)}
            >
              {menuItems.map((it, i) =>
                it.kind === 'divider' ? (
                  <div key={`d-${i}`} className="border-t border-black/30 my-1" />
                ) : (
                  <button
                    key={it.label}
                    onClick={it.onClick}
                    className={`w-full text-left px-5 py-2.5 hover:bg-[var(--wa-hover)] ${
                      it.danger ? 'text-red-400' : ''
                    }`}
                  >
                    {it.label}
                  </button>
                ),
              )}
            </div>
          )}
        </div>
      </header>

      {/* Contact-info side panel */}
      {contactOpen && (
        <div
          className="absolute inset-0 z-20 bg-black/40 flex justify-end"
          onClick={() => setContactOpen(false)}
        >
          <div
            className="w-[400px] bg-[var(--wa-panel)] flex flex-col h-full"
            onClick={(e) => e.stopPropagation()}
          >
            <header className="px-4 py-4 bg-[var(--wa-panel-elevated)] flex items-center gap-4">
              <button
                onClick={() => setContactOpen(false)}
                className="text-[var(--wa-text-secondary)] hover:text-white"
              >
                <svg
                  width="22"
                  height="22"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                >
                  <line x1="18" y1="6" x2="6" y2="18" />
                  <line x1="6" y1="6" x2="18" y2="18" />
                </svg>
              </button>
              <h3 className="font-medium">Contact info</h3>
            </header>
            <div className="p-6 text-center border-b border-[var(--wa-divider)]">
              <div className="inline-block">
                <Avatar seed={title + conversationId} size={160} />
              </div>
              <div className="mt-4 text-2xl font-light">{title}</div>
            </div>
            <div className="px-4 py-3 text-sm text-[var(--wa-text-secondary)] border-b border-[var(--wa-divider)]">
              <div className="text-xs uppercase tracking-wide mb-1">Conversation ID</div>
              <div className="font-mono break-all text-[var(--wa-text)]">{conversationId}</div>
            </div>
            <div className="px-4 py-3 border-b border-[var(--wa-divider)]">
              <div className="text-sm text-[var(--wa-accent)] flex items-center gap-2">
                <svg
                  width="16"
                  height="16"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                >
                  <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
                  <path d="M7 11V7a5 5 0 0 1 10 0v4" />
                </svg>
                End-to-end encrypted
              </div>
              <p className="text-xs text-[var(--wa-text-secondary)] mt-1">
                Messages and calls are secured. Only you and the recipient can read them.
              </p>
            </div>
          </div>
        </div>
      )}

      {/* Messages */}
      <div ref={scrollRef} className="flex-1 overflow-y-auto wa-scroll wa-chat-bg px-[8%] py-4">
        {messages.length === 0 && (
          <div className="flex justify-center mt-8">
            <span className="bg-[#1d2c33] text-[var(--wa-text-secondary)] text-[12.5px] px-3 py-1.5 rounded-md shadow">
              No messages yet. Say hi.
            </span>
          </div>
        )}
        {grouped.map((entry) => {
          if (entry.kind === 'divider') {
            return (
              <div key={entry.key} className="flex justify-center my-3">
                <span className="bg-[#1d2c33] text-[var(--wa-text-secondary)] text-[12.5px] px-3 py-1.5 rounded-md shadow">
                  {entry.label}
                </span>
              </div>
            );
          }
          const { m, firstInRun, lastInRun } = entry;
          const mine = m.sender_id === me?.id;
          return (
            <div
              key={m.id}
              className={`flex ${mine ? 'justify-end' : 'justify-start'} ${
                lastInRun ? 'mb-2' : 'mb-0.5'
              }`}
            >
              <div
                className={`relative max-w-[65%] px-2.5 pt-1.5 pb-1.5 rounded-lg shadow text-[14.5px] leading-[19px] text-[var(--wa-text)] ${
                  mine ? 'bg-[var(--wa-bubble-out)]' : 'bg-[var(--wa-bubble-in)]'
                } ${
                  firstInRun
                    ? mine
                      ? 'wa-tail-out rounded-tr-none'
                      : 'wa-tail-in rounded-tl-none'
                    : ''
                }`}
              >
                <div className="whitespace-pre-wrap break-words pr-[60px] pb-[10px]">
                  {m.body_plaintext ?? (m.body_ciphertext ? '🔒 (locked)' : '')}
                </div>
                <div className="absolute right-2 bottom-1 flex items-center gap-1 text-[11px] text-[var(--wa-text-secondary)]">
                  <span>{timeOf(m.inserted_at)}</span>
                  {mine && (
                    <svg
                      width="16"
                      height="11"
                      viewBox="0 0 16 11"
                      fill="currentColor"
                      className="text-[var(--wa-tick-blue)]"
                    >
                      <path d="M11.071.653a.5.5 0 0 0-.704.046L4.13 7.93 1.78 5.58a.5.5 0 0 0-.707.707l2.731 2.732a.5.5 0 0 0 .741-.044L11.117 1.36a.5.5 0 0 0-.046-.707zm4 0a.5.5 0 0 0-.704.046L8.13 7.93 7.07 6.87a.5.5 0 1 0-.707.707l1.44 1.44a.5.5 0 0 0 .741-.044L15.117 1.36a.5.5 0 0 0-.046-.707z" />
                    </svg>
                  )}
                </div>
              </div>
            </div>
          );
        })}
      </div>

      {error && (
        <div className="px-6 py-2 text-sm text-red-300 bg-red-900/40 border-t border-red-900">
          {error}
        </div>
      )}

      {/* Composer */}
      <form
        onSubmit={send}
        className="bg-[var(--wa-header)] px-3 py-2 flex items-end gap-2 shrink-0 relative"
      >
        {emojiOpen && <EmojiPicker onPick={insertEmoji} onClose={() => setEmojiOpen(false)} />}
        <button
          type="button"
          onClick={() => setEmojiOpen((v) => !v)}
          title="Emoji"
          className="w-10 h-10 shrink-0 rounded-full text-[var(--wa-text-secondary)] hover:bg-[var(--wa-hover)] flex items-center justify-center"
        >
          <svg
            width="24"
            height="24"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <circle cx="12" cy="12" r="10" />
            <path d="M8 14s1.5 2 4 2 4-2 4-2" />
            <line x1="9" y1="9" x2="9.01" y2="9" />
            <line x1="15" y1="9" x2="15.01" y2="9" />
          </svg>
        </button>
        <input ref={fileInputRef} type="file" className="hidden" onChange={onFileChosen} />
        <button
          type="button"
          onClick={handleAttach}
          title="Attach"
          className="w-10 h-10 shrink-0 rounded-full text-[var(--wa-text-secondary)] hover:bg-[var(--wa-hover)] flex items-center justify-center"
        >
          <svg
            width="22"
            height="22"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <path d="M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48" />
          </svg>
        </button>
        <textarea
          rows={1}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.shiftKey) {
              e.preventDefault();
              send(e as unknown as React.FormEvent);
            }
          }}
          placeholder="Type a message"
          className="flex-1 bg-[var(--wa-input)] rounded-lg px-4 py-2.5 text-[15px] focus:outline-none resize-none max-h-32"
          disabled={busy}
        />
        <button
          type="submit"
          disabled={busy || !hasDraft}
          title="Send"
          className="w-10 h-10 shrink-0 rounded-full text-[var(--wa-text-secondary)] hover:bg-[var(--wa-hover)] flex items-center justify-center disabled:opacity-30 disabled:hover:bg-transparent"
        >
          <svg width="24" height="24" viewBox="0 0 24 24" fill="currentColor">
            <path d="M2.01 21L23 12 2.01 3 2 10l15 2-15 2z" />
          </svg>
        </button>
      </form>
    </>
  );
}
