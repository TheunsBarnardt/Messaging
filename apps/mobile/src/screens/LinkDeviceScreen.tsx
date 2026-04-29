import { useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  Platform,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';

import { ApiClientError } from '../api/client';
import { getApiClient, useAuthStore } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

/**
 * Sign in via a primary-device-issued link code (instead of OTP).
 * Surfaced from PhoneEntryScreen via a "Use a code from another device" link.
 */
export default function LinkDeviceScreen(_props: ScreenProps<'LinkDevice'>) {
  const setSession = useAuthStore((s) => s.setSession);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async () => {
    if (busy) return;
    if (code.trim().length !== 6) {
      Alert.alert('Invalid code', 'Enter the 6-character code from your other device.');
      return;
    }
    setBusy(true);
    try {
      const session = await getApiClient().redeemDeviceLink(code.trim().toUpperCase(), {
        device_name: `${Platform.OS === 'ios' ? 'iPhone' : 'Android'} app`,
        platform: Platform.OS,
      });
      await setSession(session);
    } catch (err) {
      const reason =
        err instanceof ApiClientError && err.status === 401
          ? 'That code is invalid or expired.'
          : String((err as Error).message);
      Alert.alert('Could not link', reason);
    } finally {
      setBusy(false);
    }
  };

  return (
    <View style={styles.container}>
      <Text style={styles.heading}>Enter the code from your other device</Text>
      <Text style={styles.body}>
        On your already-signed-in device, open Linked devices and tap "Generate code".
      </Text>

      <TextInput
        style={styles.input}
        value={code}
        onChangeText={(t) => setCode(t.toUpperCase().slice(0, 6))}
        autoCapitalize="characters"
        autoCorrect={false}
        placeholder="ABC123"
        editable={!busy}
        maxLength={6}
        autoFocus
      />

      <TouchableOpacity
        style={[styles.button, busy && { opacity: 0.6 }]}
        onPress={submit}
        disabled={busy}
      >
        {busy ? (
          <ActivityIndicator color="#fff" />
        ) : (
          <Text style={styles.buttonText}>Link this device</Text>
        )}
      </TouchableOpacity>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, padding: 24, backgroundColor: '#fff' },
  heading: { fontSize: 22, fontWeight: '600', marginTop: 24, marginBottom: 8 },
  body: { fontSize: 14, color: '#444', marginBottom: 24 },
  input: {
    borderWidth: 1,
    borderColor: '#ccc',
    borderRadius: 8,
    paddingHorizontal: 12,
    paddingVertical: 14,
    fontSize: 24,
    letterSpacing: 8,
    textAlign: 'center',
    marginBottom: 24,
    fontFamily: Platform.OS === 'ios' ? 'Menlo' : 'monospace',
  },
  button: {
    backgroundColor: '#075E54',
    borderRadius: 8,
    paddingVertical: 14,
    alignItems: 'center',
  },
  buttonText: { color: '#fff', fontSize: 16, fontWeight: '600' },
});
