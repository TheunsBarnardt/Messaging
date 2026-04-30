'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';

import type { Call } from '@messaging/protocol';

import Avatar from '@/components/Avatar';
import { useAuthStore, getApiClient } from '@/lib/auth_store';
import { useCallsStore } from '@/lib/calls_store';

function timeOf(iso: string): string {
  const d = new Date(iso);
  const today = new Date();
  if (d.toDateString() === today.toDateString()) {
    return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  }
  return d.toLocaleString();
}

export default function CallsPage() {
  const me = useAuthStore((s) => s.user);
  const router = useRouter();
  const [calls, setCalls] = useState<Call[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      try {
        const r = await getApiClient().listCalls();
        setCalls(r.calls);
      } catch (e) {
        setError((e as Error).message);
      }
    })();
  }, []);

  const callBack = async (call: Call) => {
    try {
      await useCallsStore.getState().startOutbound(call.conversation_id, call.kind);
    } catch (e) {
      setError((e as Error).message);
    }
  };

  return (
    <main className="flex-1 flex flex-col bg-[var(--wa-panel)] text-[var(--wa-text)]">
      <header className="px-5 py-4 border-b border-[var(--wa-divider)]">
        <h1 className="text-xl font-medium">Calls</h1>
      </header>

      <div className="flex-1 overflow-y-auto wa-scroll">
        {error && <p className="px-5 py-3 text-sm text-red-400">{error}</p>}
        {calls === null && (
          <p className="px-5 py-8 text-sm text-[var(--wa-text-secondary)] text-center">Loading…</p>
        )}
        {calls?.length === 0 && (
          <p className="px-5 py-12 text-sm text-[var(--wa-text-secondary)] text-center">
            No call history yet.
          </p>
        )}
        {calls?.map((c) => {
          const outgoing = c.initiator_id === me?.id;
          const missed = c.status === 'missed' || c.status === 'declined';
          return (
            <div
              key={c.id}
              className="flex items-center gap-3 px-5 py-3 hover:bg-[var(--wa-hover)] cursor-pointer"
              onClick={() => router.push(`/app/c/${c.conversation_id}`)}
            >
              <Avatar seed={c.conversation_id} size={48} />
              <div className="flex-1 min-w-0">
                <div className={`font-medium truncate ${missed ? 'text-red-400' : ''}`}>
                  {c.conversation_id.slice(0, 8)}…
                </div>
                <div className="text-xs text-[var(--wa-text-secondary)] flex items-center gap-1">
                  <span>{outgoing ? '↗' : '↙'}</span>
                  <span className="capitalize">{c.status}</span>
                  <span>·</span>
                  <span>{timeOf(c.inserted_at)}</span>
                </div>
              </div>
              <button
                onClick={(e) => {
                  e.stopPropagation();
                  callBack(c);
                }}
                title={c.kind === 'video' ? 'Video call back' : 'Voice call back'}
                className="w-10 h-10 rounded-full hover:bg-black/30 flex items-center justify-center text-[var(--wa-accent)]"
              >
                {c.kind === 'video' ? (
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
                ) : (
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
                )}
              </button>
            </div>
          );
        })}
      </div>
    </main>
  );
}
