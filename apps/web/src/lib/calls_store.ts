'use client';

import { create } from 'zustand';

import type {
  CallActivePayload,
  CallEndedPayload,
  CallInvitePayload,
  CallSession,
} from '@messaging/protocol';

import { getApiClient } from './auth_store';

/**
 * Three states the UI can be in:
 *
 *   - `idle`: no active call.
 *   - `incoming`: someone is calling us; we have a `CallInvitePayload`.
 *   - `active`: we hold a `CallSession` (token + ws_url) — the CallScreen
 *     mounts a livekit Room.
 */
type Phase =
  | { kind: 'idle' }
  | { kind: 'incoming'; invite: CallInvitePayload }
  | { kind: 'active'; session: CallSession; outbound: boolean };

interface CallsState {
  phase: Phase;
  setIncoming: (p: CallInvitePayload) => void;
  clearIncoming: (callId?: string) => void;
  startOutbound: (conversationId: string, kind: 'audio' | 'video') => Promise<void>;
  acceptIncoming: () => Promise<void>;
  declineIncoming: () => Promise<void>;
  endActive: () => Promise<void>;
  // Server told us a call we were involved in is over.
  noteEnded: (p: CallEndedPayload) => void;
  noteActive: (p: CallActivePayload) => void;
}

export const useCallsStore = create<CallsState>((set, get) => ({
  phase: { kind: 'idle' },

  setIncoming: (invite) => {
    // Don't blow away an active call with a fresh invite from a different
    // conversation — only if we're idle.
    if (get().phase.kind === 'idle') {
      set({ phase: { kind: 'incoming', invite } });
    }
  },

  clearIncoming: (callId) => {
    const phase = get().phase;
    if (phase.kind === 'incoming' && (!callId || phase.invite.call_id === callId)) {
      set({ phase: { kind: 'idle' } });
    }
  },

  startOutbound: async (conversationId, kind) => {
    const session = await getApiClient().startCall(conversationId, kind);
    set({ phase: { kind: 'active', session, outbound: true } });
  },

  acceptIncoming: async () => {
    const phase = get().phase;
    if (phase.kind !== 'incoming') return;
    const session = await getApiClient().joinCall(phase.invite.call_id);
    set({ phase: { kind: 'active', session, outbound: false } });
  },

  declineIncoming: async () => {
    const phase = get().phase;
    if (phase.kind !== 'incoming') return;
    try {
      await getApiClient().declineCall(phase.invite.call_id);
    } catch {
      // best-effort
    }
    set({ phase: { kind: 'idle' } });
  },

  endActive: async () => {
    const phase = get().phase;
    if (phase.kind !== 'active') return;
    try {
      await getApiClient().endCall(phase.session.call.id);
    } catch {
      // best-effort
    }
    set({ phase: { kind: 'idle' } });
  },

  noteEnded: (p) => {
    const phase = get().phase;
    if (phase.kind === 'active' && phase.session.call.id === p.call_id) {
      set({ phase: { kind: 'idle' } });
    } else if (phase.kind === 'incoming' && phase.invite.call_id === p.call_id) {
      set({ phase: { kind: 'idle' } });
    }
  },

  noteActive: (_p) => {
    // No-op for now; could update UI to indicate "other side picked up".
  },
}));
