'use client';

import Link from 'next/link';

import { useSocketStore } from '@/lib/socket_store';
import type { ConnectionState } from '@/lib/socket';

interface Props {
  selectedId?: string;
  connection: ConnectionState;
  userName: string;
  onSignOut: () => void;
}

export default function Sidebar({ selectedId, connection, userName, onSignOut }: Props) {
  const conversations = useSocketStore((s) => s.conversations);

  return (
    <aside className="w-80 border-r bg-white flex flex-col">
      <header className="px-4 py-3 border-b flex items-center justify-between">
        <div>
          <div className="font-bold">{userName || 'You'}</div>
          <div className="text-xs text-gray-500 capitalize">{connection}</div>
        </div>
        <div className="flex flex-col items-end gap-1">
          <Link href="/app/devices" className="text-xs text-brand hover:underline">
            Linked devices
          </Link>
          <button onClick={onSignOut} className="text-xs text-red-600 hover:underline">
            Sign out
          </button>
        </div>
      </header>

      <div className="flex-1 overflow-y-auto">
        {conversations.length === 0 && (
          <p className="p-4 text-sm text-gray-500">
            No conversations yet. Start one from a mobile device, or join via invite.
          </p>
        )}
        {conversations.map((c) => (
          <Link
            key={c.id}
            href={`/app/c/${c.id}`}
            className={`block px-4 py-3 border-b hover:bg-gray-50 ${
              selectedId === c.id ? 'bg-gray-100' : ''
            }`}
          >
            <div className="font-medium truncate">
              {c.name ?? (c.type === 'direct' ? 'Direct message' : 'Group')}
            </div>
            <div className="text-xs text-gray-500">
              {c.last_message_at ? new Date(c.last_message_at).toLocaleString() : 'No messages yet'}
            </div>
          </Link>
        ))}
      </div>
    </aside>
  );
}
