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

import CallScreen from './CallScreen';
import ChatPane from './ChatPane';
import IncomingCallBanner from './IncomingCallBanner';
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

  return (
    <div className="flex h-screen">
      {callPhase.kind === 'incoming' && <IncomingCallBanner invite={callPhase.invite} />}
      {callPhase.kind === 'active' && (
        <CallScreen session={callPhase.session} outbound={callPhase.outbound} />
      )}
      <Sidebar
        selectedId={conversationId}
        connection={connection}
        userName={user?.display_name ?? user?.phone_e164 ?? ''}
        onSignOut={signOut}
      />
      <main className="flex-1 flex flex-col bg-[#efeae2]">
        {conversationId ? (
          <ChatPane conversationId={conversationId} />
        ) : (
          <div className="flex-1 flex items-center justify-center text-gray-500">
            Select a conversation to start chatting.
          </div>
        )}
      </main>
    </div>
  );
}
