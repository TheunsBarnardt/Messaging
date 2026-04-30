'use client';

import { useState } from 'react';
import { useRouter } from 'next/navigation';

import { getApiClient } from '@/lib/auth_store';
import { putConversation } from '@/lib/db';
import { useSocketStore } from '@/lib/socket_store';

import Avatar from './Avatar';

interface Props {
  onClose: () => void;
  myName: string;
}

/**
 * Slide-in "New chat" panel that takes over the sidebar (matches the
 * mobile WhatsApp pattern). Composes either by phone number, or by
 * picking from existing conversations as a quick-pick contact list.
 */
export default function NewChatPanel({ onClose, myName }: Props) {
  const conversations = useSocketStore((s) => s.conversations);
  const refreshConvs = useSocketStore((s) => s.refreshConversations);
  const router = useRouter();

  const [query, setQuery] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const looksLikePhone = /^\+?\d{6,}/.test(query.trim());

  const startByPhone = async () => {
    setError(null);
    setBusy(true);
    try {
      const res = await getApiClient().createDirectConversation(query.trim());
      await putConversation(res.conversation);
      await refreshConvs();
      router.push(`/app/c/${res.conversation.id}`);
      onClose();
    } catch (e) {
      const msg = (e as Error).message;
      setError(
        msg.includes('user_not_found')
          ? 'No CPF Messenger user with that number yet.'
          : msg.includes('cannot_chat_with_self')
            ? "That's your own number."
            : msg.includes('invalid_phone')
              ? 'Use international format, e.g. +27...'
              : msg,
      );
    } finally {
      setBusy(false);
    }
  };

  const matchesExisting = conversations.filter((c) => {
    const name = c.name ?? '';
    return (
      !query ||
      name.toLowerCase().includes(query.toLowerCase()) ||
      c.id.toLowerCase().includes(query.toLowerCase())
    );
  });

  return (
    <aside className="w-[400px] border-r border-[var(--wa-divider)] flex flex-col bg-[var(--wa-panel)]">
      <header className="px-4 py-4 bg-[var(--wa-panel-elevated)] flex items-center gap-4 text-[var(--wa-text)]">
        <button
          onClick={onClose}
          className="text-[var(--wa-text-secondary)] hover:text-white"
          title="Back"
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
            <line x1="19" y1="12" x2="5" y2="12" />
            <polyline points="12 19 5 12 12 5" />
          </svg>
        </button>
        <h2 className="text-base font-medium">New chat</h2>
      </header>

      <div className="px-3 py-2 bg-[var(--wa-panel)]">
        <div className="relative">
          <svg
            width="18"
            height="18"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            className="absolute left-3 top-1/2 -translate-y-1/2 text-[var(--wa-text-secondary)]"
          >
            <circle cx="11" cy="11" r="8" />
            <path d="m21 21-4.3-4.3" />
          </svg>
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search name or number"
            autoFocus
            className="w-full bg-[var(--wa-input)] rounded-lg pl-10 pr-3 py-2 text-sm focus:outline-none"
          />
        </div>
      </div>

      <div className="flex-1 overflow-y-auto wa-scroll">
        {looksLikePhone && (
          <button
            onClick={startByPhone}
            disabled={busy}
            className="w-full flex items-center gap-3 px-4 py-3 hover:bg-[var(--wa-hover)] text-left disabled:opacity-50"
          >
            <div className="w-12 h-12 rounded-full bg-[var(--wa-accent)] flex items-center justify-center text-white">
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
                <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
              </svg>
            </div>
            <div className="flex-1 min-w-0">
              <div className="font-medium">
                {busy ? 'Starting…' : `Start chat with ${query.trim()}`}
              </div>
              <div className="text-sm text-[var(--wa-text-secondary)]">
                Send a CPF Messenger message
              </div>
            </div>
          </button>
        )}

        {error && <div className="px-4 py-2 text-xs text-red-400">{error}</div>}

        <div className="px-4 py-2 text-xs uppercase tracking-wide text-[var(--wa-text-secondary)]">
          {matchesExisting.length === 0 ? 'No matching contacts' : 'Recent chats'}
        </div>

        {matchesExisting.map((c) => {
          const display = c.name ?? (c.type === 'direct' ? 'Direct chat' : 'Group');
          return (
            <button
              key={c.id}
              onClick={() => {
                router.push(`/app/c/${c.id}`);
                onClose();
              }}
              className="w-full flex items-center gap-3 px-4 py-3 hover:bg-[var(--wa-hover)] text-left"
            >
              <Avatar seed={display + c.id} size={48} />
              <div className="flex-1 min-w-0">
                <div className="font-medium truncate">{display}</div>
                <div className="text-sm text-[var(--wa-text-secondary)] truncate">
                  {c.last_message_at
                    ? `Last activity ${new Date(c.last_message_at).toLocaleString()}`
                    : 'No messages yet'}
                </div>
              </div>
            </button>
          );
        })}

        <div className="px-4 py-2 text-xs uppercase tracking-wide text-[var(--wa-text-secondary)] mt-4">
          You
        </div>
        <div className="flex items-center gap-3 px-4 py-3">
          <Avatar seed={myName} size={48} />
          <div className="flex-1 min-w-0">
            <div className="font-medium truncate">{myName} (You)</div>
            <div className="text-sm text-[var(--wa-text-secondary)]">
              Self-chat is not yet supported.
            </div>
          </div>
        </div>
      </div>
    </aside>
  );
}
