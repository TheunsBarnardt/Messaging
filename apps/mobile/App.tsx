import { useEffect } from 'react';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';

import RootNavigator from './src/navigation/RootNavigator';
import { useAuthStore } from './src/state/auth_store';
import { useSocketStore } from './src/state/socket_store';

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
