import { useEffect } from 'react';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';

import RootNavigator from './src/navigation/RootNavigator';
import { clearConversationKeyCache } from './src/crypto/conversation_session';
import { ensureIdentityKey } from './src/crypto';
import {
  ensureBackgroundSyncRegistered,
  registerBackgroundSyncTask,
  unregisterBackgroundSync,
} from './src/offline/background_sync';
import { registerForPushNotifications } from './src/push';
import { useAuthStore } from './src/state/auth_store';
import { useSocketStore } from './src/state/socket_store';

// Define the background-sync task at module load — required by TaskManager so
// the native runtime can locate the handler when it wakes the JS engine.
registerBackgroundSyncTask();

export default function App() {
  const initAuth = useAuthStore((s) => s.init);
  const status = useAuthStore((s) => s.status);
  const startSocket = useSocketStore((s) => s.start);

  useEffect(() => {
    initAuth().catch((err) => console.warn('auth init failed', err));
  }, [initAuth]);

  useEffect(() => {
    if (status === 'authenticated') {
      // Generate + upload identity key on first auth; idempotent on later launches.
      ensureIdentityKey().catch((err) => console.warn('identity key bootstrap failed', err));
      startSocket().catch((err) => console.warn('socket start failed', err));
      ensureBackgroundSyncRegistered().catch((err) => console.warn('bg sync register failed', err));
      // Request push permissions + register the device token. Idempotent.
      registerForPushNotifications().catch((err) => console.warn('push registration failed', err));
    } else if (status === 'unauthenticated') {
      unregisterBackgroundSync().catch(() => undefined);
      clearConversationKeyCache();
      // Note: we deliberately keep the identity secret in SecureStore across
      // sign-out/in cycles for the same user. Clearing it would invalidate
      // every wrapped key on the server. Wipe it only on app reinstall.
    }
  }, [status, startSocket]);

  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        <StatusBar style="auto" />
        <RootNavigator />
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
