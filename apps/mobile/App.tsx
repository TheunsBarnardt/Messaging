import { useEffect } from 'react';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';

import RootNavigator from './src/navigation/RootNavigator';
import {
  ensureBackgroundSyncRegistered,
  registerBackgroundSyncTask,
  unregisterBackgroundSync,
} from './src/offline/background_sync';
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
      startSocket().catch((err) => console.warn('socket start failed', err));
      ensureBackgroundSyncRegistered().catch((err) => console.warn('bg sync register failed', err));
    } else if (status === 'unauthenticated') {
      unregisterBackgroundSync().catch(() => undefined);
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
