/**
 * Phase 9 push notifications.
 *
 * Flow:
 *   1. On auth, request the user's permission (or quietly check if already granted).
 *   2. Get the FCM (Android) / APNs (iOS) token via expo-notifications.
 *   3. Upload token to the server.
 *   4. Register a foreground notification handler (silent for our data-only
 *      pushes — we ignore them since the conversation channel pushes the
 *      same `inbox:new` event to the live socket).
 *   5. Register a background handler that triggers `runOnce()` from the
 *      background-sync module so newly received messages are pulled in.
 */
import * as Device from 'expo-device';
import * as Notifications from 'expo-notifications';
import { Platform } from 'react-native';

import * as SecureStore from 'expo-secure-store';

import { getApiClient } from '../state/auth_store';
import { runOnce as runBackgroundSync } from '../offline/background_sync';

const STORED_TOKEN_KEY = 'push.token';

// Foreground handler — for data-only pushes, we don't surface a banner since
// the active socket has already delivered the event in real-time. Edit if
// you decide to render in-app notifications instead.
Notifications.setNotificationHandler({
  handleNotification: async () => ({
    shouldShowBanner: false,
    shouldShowList: false,
    shouldPlaySound: false,
    shouldSetBadge: false,
  }),
});

export async function registerForPushNotifications(): Promise<string | null> {
  if (!Device.isDevice && Platform.OS !== 'web') {
    // Emulators/simulators can't always mint real push tokens. Skip.
    console.log('push: not a physical device, skipping registration');
    return null;
  }

  const existing = await Notifications.getPermissionsAsync();
  let status = existing.status;
  if (status !== 'granted') {
    const requested = await Notifications.requestPermissionsAsync();
    status = requested.status;
  }
  if (status !== 'granted') {
    console.log('push: permission denied');
    return null;
  }

  // Get the platform-native token. For Android we want the FCM token; for
  // iOS the APNs token. expo-notifications handles the platform plumbing.
  let pushToken: string | null = null;
  try {
    if (Platform.OS === 'android') {
      const { data } = await Notifications.getDevicePushTokenAsync();
      pushToken = String(data);
    } else if (Platform.OS === 'ios') {
      const { data } = await Notifications.getDevicePushTokenAsync();
      pushToken = String(data);
    } else {
      // Web — we'll add web push in a later phase.
      return null;
    }
  } catch (e) {
    console.warn('push: getDevicePushTokenAsync failed', e);
    return null;
  }

  if (!pushToken) return null;

  try {
    await getApiClient().registerPushDevice({
      platform: Platform.OS === 'ios' ? 'ios' : 'android',
      push_token: pushToken,
      app_version: '0.1.0',
      device_model: Device.modelName ?? undefined,
    });
    await SecureStore.setItemAsync(STORED_TOKEN_KEY, pushToken);
  } catch (e) {
    console.warn('push: server registration failed', e);
  }

  return pushToken;
}

/**
 * Background handler — wakes briefly to drain a sync. Wire from
 * `Notifications.addNotificationResponseReceivedListener` in App.tsx
 * (or use a TaskManager task on iOS for true background; deferred).
 */
export async function handleBackgroundNotification() {
  try {
    await runBackgroundSync();
  } catch (e) {
    console.warn('push: background sync failed', e);
  }
}

export async function unregisterPush() {
  const token = await SecureStore.getItemAsync(STORED_TOKEN_KEY);
  if (!token) return;
  try {
    await getApiClient().unregisterPushDevice(token);
  } catch {
    // ignore — the token might already be cleared on the server
  }
  await SecureStore.deleteItemAsync(STORED_TOKEN_KEY);
}
