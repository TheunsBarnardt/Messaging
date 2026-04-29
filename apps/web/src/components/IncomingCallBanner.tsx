'use client';

import type { CallInvitePayload } from '@messaging/protocol';

import { useCallsStore } from '@/lib/calls_store';

interface Props {
  invite: CallInvitePayload;
}

export default function IncomingCallBanner({ invite }: Props) {
  const accept = useCallsStore((s) => s.acceptIncoming);
  const decline = useCallsStore((s) => s.declineIncoming);

  return (
    <div className="fixed top-0 left-0 right-0 z-40 bg-brand text-white shadow-lg">
      <div className="max-w-2xl mx-auto px-6 py-4 flex items-center gap-4">
        <div className="text-2xl animate-pulse">📞</div>
        <div className="flex-1">
          <div className="font-semibold">Incoming {invite.kind} call</div>
          <div className="text-sm opacity-80">
            from {invite.initiator_name ?? invite.initiator_id.slice(0, 8)}
          </div>
        </div>
        <button
          onClick={() => decline()}
          className="px-4 py-2 rounded-md bg-red-600 hover:bg-red-700"
        >
          Decline
        </button>
        <button
          onClick={() => accept()}
          className="px-4 py-2 rounded-md bg-green-600 hover:bg-green-700"
        >
          Accept
        </button>
      </div>
    </div>
  );
}
