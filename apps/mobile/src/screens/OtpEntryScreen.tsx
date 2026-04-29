import { useState } from 'react';
import { Platform } from 'react-native';
import {
  ActivityIndicator,
  Alert,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';

import { ApiClientError } from '../api/client';
import { getApiClient, useAuthStore } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function OtpEntryScreen({ route }: ScreenProps<'OtpEntry'>) {
  const { phone } = route.params;
  const setSession = useAuthStore((s) => s.setSession);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async () => {
    if (busy) return;
    if (!/^\d{6}$/.test(code)) {
      Alert.alert('Invalid code', 'Enter the 6-digit code we sent.');
      return;
    }

    setBusy(true);
    try {
      const session = await getApiClient().verifyOtp(phone, code, {
        device_name: `${Platform.OS === 'ios' ? 'iPhone' : 'Android'} app`,
        platform: Platform.OS,
      });
      await setSession(session);
      // Navigation will react to auth status change.
    } catch (err) {
      if (err instanceof ApiClientError && err.status === 401) {
        const reason = err.body?.error?.message;
        Alert.alert(
          'Verification failed',
          reason === 'expired'
            ? 'Code expired — request a new one.'
            : reason === 'too_many_attempts'
              ? 'Too many attempts — request a new code.'
              : 'Invalid code.',
        );
      } else {
        Alert.alert('Error', String((err as Error).message));
      }
    } finally {
      setBusy(false);
    }
  };

  return (
    <View style={styles.container}>
      <Text style={styles.heading}>Enter the 6-digit code</Text>
      <Text style={styles.body}>Sent to {phone}</Text>

      <TextInput
        style={styles.input}
        value={code}
        onChangeText={(t) => setCode(t.replace(/\D/g, '').slice(0, 6))}
        keyboardType="number-pad"
        placeholder="123456"
        editable={!busy}
        maxLength={6}
        autoFocus
      />

      <TouchableOpacity
        style={[styles.button, busy && styles.buttonDisabled]}
        onPress={submit}
        disabled={busy}
      >
        {busy ? <ActivityIndicator color="#fff" /> : <Text style={styles.buttonText}>Verify</Text>}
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
  },
  button: {
    backgroundColor: '#007aff',
    borderRadius: 8,
    paddingVertical: 14,
    alignItems: 'center',
  },
  buttonDisabled: { opacity: 0.6 },
  buttonText: { color: '#fff', fontSize: 16, fontWeight: '600' },
});
