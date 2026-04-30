'use client';

import { useEffect } from 'react';

import { useAuthStore } from '@/lib/auth_store';
import { ensureIdentityKey } from '@/lib/crypto';
import { getApiClient } from '@/lib/auth_store';
import { clearConversationKeyCache } from '@/lib/conversation_session';
import { useSocketStore } from '@/lib/socket_store';
import { clearAll } from '@/lib/db';
import { registerWebPush, unregisterWebPush } from '@/lib/push';

import { useCallsStore } from '@/lib/calls_store';

import { useState } from 'react';

import CallScreen from './CallScreen';
import ChatPane from './ChatPane';
import IncomingCallBanner from './IncomingCallBanner';
import LeftRail from './LeftRail';
import NewChatPanel from './NewChatPanel';
import Sidebar from './Sidebar';

interface Props {
  conversationId?: string;
}

export default function AppShell({ conversationId }: Props) {
  const start = useSocketStore((s) => s.start);
  const stop = useSocketStore((s) => s.stop);
  const connection = useSocketStore((s) => s.connection);
  const user = useAuthStore((s) => s.user);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      if (!user) return;
      try {
        await ensureIdentityKey((pub) => getApiClient().uploadIdentityKey(pub));
        if (!cancelled) await start();
        if (!cancelled) registerWebPush().catch(() => {});
      } catch (e) {
        console.warn('app: bootstrap failed', e);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [user, start]);

  const signOut = async () => {
    if (!confirm('Sign out?')) return;
    try {
      await unregisterWebPush();
    } catch {}
    const rt = useAuthStore.getState().refreshToken;
    try {
      if (rt) await getApiClient().logout(rt);
    } catch {}
    stop();
    clearConversationKeyCache();
    await clearAll();
    await useAuthStore.getState().clear();
  };

  const callPhase = useCallsStore((s) => s.phase);
  const [newChatOpen, setNewChatOpen] = useState(false);
  const myName = user?.display_name ?? user?.phone_e164 ?? '';

  return (
    <div className="flex h-screen">
      {callPhase.kind === 'incoming' && <IncomingCallBanner invite={callPhase.invite} />}
      {callPhase.kind === 'active' && (
        <CallScreen session={callPhase.session} outbound={callPhase.outbound} />
      )}
      <LeftRail onSignOut={signOut} />
      {newChatOpen ? (
        <NewChatPanel onClose={() => setNewChatOpen(false)} myName={myName} />
      ) : (
        <Sidebar
          selectedId={conversationId}
          connection={connection}
          userName={myName}
          onSignOut={signOut}
          onNewChat={() => setNewChatOpen(true)}
        />
      )}
      <main className="flex-1 flex flex-col wa-chat-bg relative">
        {conversationId ? (
          <ChatPane conversationId={conversationId} />
        ) : (
          <div className="flex-1 flex flex-col items-center justify-center text-center text-[var(--wa-text-secondary)] px-8">
            <div className="w-40 h-40 rounded-full bg-[var(--wa-panel-elevated)] flex items-center justify-center mb-6 shadow-lg">
              <svg
                width="72"
                height="72"
                viewBox="0 0 24 24"
                fill="currentColor"
                className="text-[var(--wa-text-secondary)]"
              >
                <path d="M20 2H4c-1.1 0-2 .9-2 2v18l4-4h14c1.1 0 2-.9 2-2V4c0-1.1-.9-2-2-2z" />
              </svg>
            </div>
            <h2 className="text-2xl font-light text-[var(--wa-text)] mb-2">CPF Messenger</h2>
            <p className="max-w-md text-sm">
              Send and receive messages without keeping your phone online. Use CPF Messenger on up
              to four linked devices and one phone at the same time.
            </p>
            <p className="mt-8 text-xs flex items-center gap-1">
              <svg
                width="14"
                height="14"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="2"
              >
                <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
                <path d="M7 11V7a5 5 0 0 1 10 0v4" />
              </svg>
              End-to-end encrypted
            </p>
          </div>
        )}
      </main>
    </div>
  );
}
