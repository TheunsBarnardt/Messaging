import { useCallback, useEffect, useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  FlatList,
  Platform,
  RefreshControl,
  StyleSheet,
  Text,
  TouchableOpacity,
  View,
} from 'react-native';

import type { DeviceLinkCode, DeviceSummary } from '@messaging/protocol';

import { getApiClient } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function DevicesScreen(_props: ScreenProps<'Devices'>) {
  const [devices, setDevices] = useState<DeviceSummary[] | null>(null);
  const [code, setCode] = useState<DeviceLinkCode | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const r = await getApiClient().listDevices();
    setDevices(r.devices);
  }, []);

  useEffect(() => {
    load().catch((e) => Alert.alert('Error', String((e as Error).message)));
  }, [load]);

  const generateCode = async () => {
    setBusy(true);
    try {
      setCode(await getApiClient().createDeviceLink());
    } catch (e) {
      Alert.alert('Error', String((e as Error).message));
    } finally {
      setBusy(false);
    }
  };

  const revoke = (id: string) => {
    Alert.alert('Sign device out?', 'It will need to sign in again to use this account.', [
      { text: 'Cancel', style: 'cancel' },
      {
        text: 'Sign out',
        style: 'destructive',
        onPress: async () => {
          try {
            await getApiClient().revokeDevice(id);
            await load();
          } catch (e) {
            Alert.alert('Error', String((e as Error).message));
          }
        },
      },
    ]);
  };

  return (
    <View style={styles.container}>
      <View style={styles.codeBox}>
        <Text style={styles.section}>Link a new device</Text>
        <Text style={styles.body}>
          Generate a one-time code, then enter it on your other device's sign-in screen.
        </Text>
        <TouchableOpacity onPress={generateCode} disabled={busy} style={styles.button}>
          {busy ? (
            <ActivityIndicator color="#fff" />
          ) : (
            <Text style={styles.buttonText}>Generate code</Text>
          )}
        </TouchableOpacity>
        {code && (
          <View style={styles.codeDisplay}>
            <Text style={styles.codeText}>{code.code}</Text>
            <Text style={styles.body}>
              expires {new Date(code.expires_at).toLocaleTimeString()}
            </Text>
          </View>
        )}
      </View>

      <Text style={styles.section}>Active devices</Text>
      <FlatList
        data={devices ?? []}
        keyExtractor={(d) => d.id}
        refreshControl={
          <RefreshControl refreshing={false} onRefresh={() => load().catch(() => undefined)} />
        }
        ListEmptyComponent={
          <Text style={styles.body}>
            {devices === null ? 'Loading…' : 'No devices recorded yet.'}
          </Text>
        }
        renderItem={({ item }) => (
          <View style={styles.row}>
            <View style={{ flex: 1 }}>
              <Text style={styles.deviceName}>
                {item.name ?? item.platform ?? 'Unknown device'}
              </Text>
              <Text style={styles.deviceMeta}>
                {item.platform ?? ''}
                {item.platform && item.user_agent ? ' · ' : ''}
                {item.user_agent?.slice(0, 50) ?? ''}
              </Text>
              <Text style={styles.deviceMeta}>
                last seen {new Date(item.last_seen_at).toLocaleString()}
              </Text>
            </View>
            <TouchableOpacity onPress={() => revoke(item.id)}>
              <Text style={styles.revoke}>Sign out</Text>
            </TouchableOpacity>
          </View>
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, padding: 16, backgroundColor: '#fff' },
  section: {
    fontSize: 13,
    color: '#888',
    marginTop: 12,
    marginBottom: 8,
    textTransform: 'uppercase',
  },
  body: { fontSize: 13, color: '#444', marginBottom: 8 },
  codeBox: { paddingBottom: 16, borderBottomColor: '#eee', borderBottomWidth: 1 },
  button: {
    backgroundColor: '#075E54',
    borderRadius: 8,
    paddingVertical: 12,
    alignItems: 'center',
    marginTop: 4,
  },
  buttonText: { color: '#fff', fontWeight: '600' },
  codeDisplay: {
    marginTop: 12,
    padding: 12,
    backgroundColor: '#f6f6f6',
    borderRadius: 8,
    alignItems: 'center',
  },
  codeText: {
    fontSize: 32,
    fontFamily: Platform.OS === 'ios' ? 'Menlo' : 'monospace',
    letterSpacing: 8,
    marginBottom: 4,
  },
  row: { flexDirection: 'row', alignItems: 'center', paddingVertical: 12 },
  deviceName: { fontSize: 16, fontWeight: '500' },
  deviceMeta: { fontSize: 12, color: '#888', marginTop: 2 },
  revoke: { color: '#c00', fontSize: 14, padding: 6 },
});
