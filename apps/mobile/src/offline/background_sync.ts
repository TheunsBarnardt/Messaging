import * as BackgroundFetch from 'expo-background-fetch';
import * as TaskManager from 'expo-task-manager';

import { ApiClient } from '../api/client';
import { MessagingSocket } from '../api/socket';
import {
  listConversations,
  maxSeq,
  setUnread,
  upsertConversation,
  upsertMessage,
} from '../db/repo';
import { loadSession, patchAccessToken } from '../state/secure_storage';

export const BACKGROUND_SYNC_TASK = 'cpf-messenger.background-sync';

/**
 * Define the background-fetch task. Must be called at module load so the
 * native runtime can find the handler when it wakes the JS engine without
 * the React tree being mounted.
 */
export function registerBackgroundSyncTask() {
  if (TaskManager.isTaskDefined(BACKGROUND_SYNC_TASK)) return;

  TaskManager.defineTask(BACKGROUND_SYNC_TASK, async () => {
    try {
      const ok = await runOnce();
      return ok
        ? BackgroundFetch.BackgroundFetchResult.NewData
        : BackgroundFetch.BackgroundFetchResult.NoData;
    } catch (e) {
      console.warn('background sync failed', e);
      return BackgroundFetch.BackgroundFetchResult.Failed;
    }
  });
}

export async function ensureBackgroundSyncRegistered() {
  registerBackgroundSyncTask();

  const status = await BackgroundFetch.getStatusAsync();
  if (status === BackgroundFetch.BackgroundFetchStatus.Restricted) return;

  const isRegistered = await TaskManager.isTaskRegisteredAsync(BACKGROUND_SYNC_TASK);
  if (isRegistered) return;

  await BackgroundFetch.registerTaskAsync(BACKGROUND_SYNC_TASK, {
    // iOS floor; Android may execute more often. The OS still has the final say.
    minimumInterval: 15 * 60,
    stopOnTerminate: false,
    startOnBoot: true,
  });
}

export async function unregisterBackgroundSync() {
  const isRegistered = await TaskManager.isTaskRegisteredAsync(BACKGROUND_SYNC_TASK);
  if (isRegistered) {
    await BackgroundFetch.unregisterTaskAsync(BACKGROUND_SYNC_TASK);
  }
}

/**
 * Single-shot drain. Exported for manual triggering (Settings -> "Sync now"
 * is a useful dev affordance).
 *
 * Returns true if at least one new message was persisted.
 */
export async function runOnce(): Promise<boolean> {
  const session = await loadSession();
  if (!session) return false;

  let access = session.accessToken;
  const refresh = async () => {
    try {
      const res = await new ApiClient().refreshToken(session.refreshToken);
      await patchAccessToken(res.access_token, res.access_expires_at ?? null);
      access = res.access_token;
      return access;
    } catch {
      return null;
    }
  };

  // Verify the token still works (refresh if needed).
  const probe = new ApiClient({ getAccessToken: () => access, refresh });
  try {
    await probe.me();
  } catch {
    return false;
  }

  let drained = false;

  const socket = new MessagingSocket({ getAccessToken: () => access });
  await socket.connect();

  try {
    const ch = socket.userChannel(session.user.id, {
      onSyncInitial: async (payload) => {
        for (const conv of payload.conversations) {
          await upsertConversation(conv, payload.unread_counts[conv.id] ?? 0);
        }
      },
    });

    await ch.join();

    const conversations = await listConversations();
    for (const conv of conversations) {
      const since = await maxSeq(conv.id);
      try {
        const res = await ch.syncSince({ conversation_id: conv.id, since_seq: since });
        for (const m of res.messages) {
          await upsertMessage(m);
          drained = true;
        }
        if (res.messages.length > 0) {
          // Approximate — the server is the authority. Refreshing the count
          // properly requires another round-trip; defer to next foreground tick.
          const conv2 = conversations.find((c) => c.id === conv.id);
          if (conv2) {
            await setUnread(conv.id, conv2.unreadCount + res.messages.length);
          }
        }
      } catch {
        // best-effort
      }
    }
  } finally {
    socket.disconnect();
  }

  return drained;
}
