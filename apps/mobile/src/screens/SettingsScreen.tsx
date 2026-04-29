import { useState } from 'react';
import { Alert, StyleSheet, Text, TouchableOpacity, View } from 'react-native';

import { runOnce } from '../offline/background_sync';
import { unregisterPush } from '../push';
import { getApiClient, useAuthStore } from '../state/auth_store';
import { useSocketStore } from '../state/socket_store';
import type { ScreenProps } from '../navigation/types';

export default function SettingsScreen({ navigation }: ScreenProps<'Settings'>) {
  const user = useAuthStore((s) => s.user);
  const refreshToken = useAuthStore((s) => s.refreshToken);
  const clear = useAuthStore((s) => s.clear);
  const stop = useSocketStore((s) => s.stop);
  const [syncing, setSyncing] = useState(false);

  const syncNow = async () => {
    if (syncing) return;
    setSyncing(true);
    try {
      const drained = await runOnce();
      Alert.alert('Sync complete', drained ? 'New messages received.' : 'No new messages.');
    } catch (e) {
      Alert.alert('Sync failed', String((e as Error).message));
    } finally {
      setSyncing(false);
    }
  };

  const signOut = async () => {
    Alert.alert('Sign out?', 'You will need to verify your phone again.', [
      { text: 'Cancel', style: 'cancel' },
      {
        text: 'Sign out',
        style: 'destructive',
        onPress: async () => {
          try {
            await unregisterPush();
          } catch {
            // best-effort
          }
          try {
            if (refreshToken) await getApiClient().logout(refreshToken);
          } catch {
            // ignore — local clear is what matters
          }
          stop();
          await clear();
        },
      },
    ]);
  };

  return (
    <View style={styles.container}>
      <Text style={styles.section}>Account</Text>
      <Text style={styles.line}>Phone: {user?.phone_e164}</Text>
      <Text style={styles.line}>Name: {user?.display_name ?? 'Not set'}</Text>

      <TouchableOpacity style={styles.row} onPress={() => navigation.navigate('Profile')}>
        <Text style={styles.rowText}>Edit profile</Text>
      </TouchableOpacity>

      <TouchableOpacity style={styles.row} onPress={() => navigation.navigate('Devices')}>
        <Text style={styles.rowText}>Linked devices</Text>
      </TouchableOpacity>

      <TouchableOpacity style={styles.row} onPress={syncNow} disabled={syncing}>
        <Text style={styles.rowText}>{syncing ? 'Syncing…' : 'Sync now'}</Text>
      </TouchableOpacity>

      <TouchableOpacity style={[styles.row, styles.danger]} onPress={signOut}>
        <Text style={[styles.rowText, styles.dangerText]}>Sign out</Text>
      </TouchableOpacity>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, padding: 24, backgroundColor: '#fff' },
  section: { fontSize: 12, color: '#888', marginTop: 12, textTransform: 'uppercase' },
  line: { fontSize: 16, marginTop: 6 },
  row: { paddingVertical: 14, borderTopColor: '#eee', borderTopWidth: 1, marginTop: 8 },
  rowText: { fontSize: 16 },
  danger: { borderTopColor: '#fee', marginTop: 24 },
  dangerText: { color: '#c00' },
});
