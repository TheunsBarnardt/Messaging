'use client';

import { useMemo, useState } from 'react';
import Link from 'next/link';

import { useSocketStore } from '@/lib/socket_store';
import type { ConnectionState } from '@/lib/socket';

import Avatar from './Avatar';

interface Props {
  selectedId?: string;
  connection: ConnectionState;
  userName: string;
  onSignOut: () => void;
  onNewChat: () => void;
}

type Filter = 'all' | 'unread' | 'favourites' | 'groups';

function relTime(iso: string | null): string {
  if (!iso) return '';
  const d = new Date(iso);
  const today = new Date();
  if (d.toDateString() === today.toDateString()) {
    return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  }
  const y = new Date(today);
  y.setDate(today.getDate() - 1);
  if (d.toDateString() === y.toDateString()) return 'Yesterday';
  const diffDays = (today.getTime() - d.getTime()) / 86_400_000;
  if (diffDays < 7) {
    return d.toLocaleDateString(undefined, { weekday: 'short' });
  }
  return d.toLocaleDateString();
}

const FILTERS: Array<{ key: Filter; label: string }> = [
  { key: 'all', label: 'All' },
  { key: 'unread', label: 'Unread' },
  { key: 'favourites', label: 'Favourites' },
  { key: 'groups', label: 'Groups' },
];

export default function Sidebar({ selectedId, connection, userName, onSignOut, onNewChat }: Props) {
  const conversations = useSocketStore((s) => s.conversations);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<Filter>('all');
  const [menuOpen, setMenuOpen] = useState(false);
  const _ = userName;
  void _;

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return conversations.filter((c) => {
      if (filter === 'groups' && c.type !== 'group') return false;
      // unread/favourites placeholders — we don't track these yet
      if (q) {
        return (c.name ?? '').toLowerCase().includes(q) || c.id.toLowerCase().includes(q);
      }
      return true;
    });
  }, [conversations, search, filter]);

  return (
    <aside className="w-[420px] border-r border-[var(--wa-divider)] flex flex-col bg-[var(--wa-panel)]">
      {/* Header — title + actions */}
      <header className="px-5 pt-5 pb-3 flex items-center justify-between">
        <h1 className="text-2xl font-bold text-[var(--wa-text)]">Chats</h1>
        <div className="flex items-center gap-1 text-[var(--wa-text-secondary)] relative">
          <button
            onClick={onNewChat}
            title="New chat"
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
              <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z" />
              <line x1="12" y1="8" x2="12" y2="14" />
              <line x1="9" y1="11" x2="15" y2="11" />
            </svg>
          </button>
          <button
            onClick={() => setMenuOpen((v) => !v)}
            title="Menu"
            className="w-10 h-10 rounded-full hover:bg-[var(--wa-hover)] flex items-center justify-center"
          >
            <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
              <circle cx="12" cy="5" r="2" />
              <circle cx="12" cy="12" r="2" />
              <circle cx="12" cy="19" r="2" />
            </svg>
          </button>
          {menuOpen && (
            <div
              className="absolute right-0 top-12 z-20 bg-[var(--wa-panel-elevated)] shadow-2xl rounded-md py-2 min-w-[220px] text-sm border border-black/30"
              onMouseLeave={() => setMenuOpen(false)}
            >
              {(
                [
                  ['New group', '/app/new-group'],
                  ['Linked devices', '/app/devices'],
                  ['Settings', '/app/settings'],
                ] as const
              ).map(([label, href]) => (
                <Link
                  key={label}
                  href={href}
                  onClick={() => setMenuOpen(false)}
                  className="block px-4 py-2.5 hover:bg-[var(--wa-hover)]"
                >
                  {label}
                </Link>
              ))}
              <div className="border-t border-black/30 my-1" />
              <button
                onClick={onSignOut}
                className="w-full text-left px-4 py-2.5 hover:bg-[var(--wa-hover)] text-red-400"
              >
                Log out
              </button>
            </div>
          )}
        </div>
      </header>

      {/* Search */}
      <div className="px-3 pb-2">
        <div className="relative">
          <svg
            width="18"
            height="18"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            className="absolute left-4 top-1/2 -translate-y-1/2 text-[var(--wa-text-secondary)]"
          >
            <circle cx="11" cy="11" r="8" />
            <path d="m21 21-4.3-4.3" />
          </svg>
          <input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search"
            className="w-full bg-[var(--wa-input)] rounded-full pl-12 pr-4 py-2 text-sm focus:outline-none focus:ring-1 focus:ring-[var(--wa-accent)]"
          />
        </div>
      </div>

      {/* Filter pills */}
      <div className="px-3 pb-2 flex items-center gap-2 overflow-x-auto wa-scroll">
        {FILTERS.map((f) => (
          <button
            key={f.key}
            onClick={() => setFilter(f.key)}
            className={`px-3 py-1 rounded-full text-xs font-medium whitespace-nowrap ${
              filter === f.key
                ? 'bg-[#103629] text-[var(--wa-accent)]'
                : 'bg-[var(--wa-input)] text-[var(--wa-text-secondary)] hover:bg-[var(--wa-hover)]'
            }`}
          >
            {f.label}
          </button>
        ))}
      </div>

      {/* Conversation list */}
      <div className="flex-1 overflow-y-auto wa-scroll">
        {filtered.length === 0 && (
          <div className="p-6 text-sm text-[var(--wa-text-secondary)] text-center">
            {conversations.length === 0
              ? 'No conversations yet. Tap the new-chat icon above.'
              : 'No matches.'}
          </div>
        )}
        {filtered.map((c) => {
          const display = c.name ?? (c.type === 'direct' ? 'Direct chat' : 'Group');
          const isSelected = selectedId === c.id;
          return (
            <Link
              key={c.id}
              href={`/app/c/${c.id}`}
              className={`flex items-center gap-3 pl-4 pr-3 py-3 hover:bg-[var(--wa-hover)] ${
                isSelected ? 'bg-[var(--wa-hover)]' : ''
              }`}
            >
              <Avatar seed={display + c.id} size={50} />
              <div className="flex-1 min-w-0 border-b border-[var(--wa-divider)] pb-3 -mb-3">
                <div className="flex items-center justify-between gap-2">
                  <div className="font-normal truncate text-[17px]">{display}</div>
                  <div className="text-[12px] text-[var(--wa-text-secondary)] shrink-0">
                    {relTime(c.last_message_at)}
                  </div>
                </div>
                <div className="text-[14px] text-[var(--wa-text-secondary)] truncate">
                  {c.last_message_at ? `seq ${c.last_message_seq}` : 'No messages yet'}
                </div>
              </div>
            </Link>
          );
        })}
      </div>
    </aside>
  );
}
