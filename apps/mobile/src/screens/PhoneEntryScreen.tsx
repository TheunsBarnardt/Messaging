import { useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  KeyboardAvoidingView,
  Platform,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
} from 'react-native';

import { ApiClientError } from '../api/client';
import { getApiClient } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function PhoneEntryScreen({ navigation }: ScreenProps<'PhoneEntry'>) {
  const [phone, setPhone] = useState('+1');
  const [busy, setBusy] = useState(false);

  const submit = async () => {
    if (busy) return;
    if (!phone.startsWith('+') || phone.length < 8) {
      Alert.alert('Invalid number', 'Phone must be in international format, e.g. +14155552671');
      return;
    }

    setBusy(true);
    try {
      await getApiClient().requestOtp(phone);
      navigation.navigate('OtpEntry', { phone });
    } catch (err) {
      if (err instanceof ApiClientError && err.status === 429) {
        Alert.alert('Too many requests', 'Please wait before trying again.');
      } else if (err instanceof ApiClientError && err.status === 422) {
        Alert.alert('Invalid number', err.body?.error?.message ?? 'Phone number not recognised.');
      } else {
        Alert.alert('Error', String((err as Error).message));
      }
    } finally {
      setBusy(false);
    }
  };

  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
      style={styles.container}
    >
      <Text style={styles.heading}>Enter your phone number</Text>
      <Text style={styles.body}>We'll text you a 6-digit code to verify it.</Text>

      <TextInput
        style={styles.input}
        value={phone}
        onChangeText={setPhone}
        autoCapitalize="none"
        autoCorrect={false}
        keyboardType="phone-pad"
        placeholder="+14155552671"
        editable={!busy}
      />

      <TouchableOpacity
        style={[styles.button, busy && styles.buttonDisabled]}
        onPress={submit}
        disabled={busy}
      >
        {busy ? (
          <ActivityIndicator color="#fff" />
        ) : (
          <Text style={styles.buttonText}>Continue</Text>
        )}
      </TouchableOpacity>

      <TouchableOpacity
        onPress={() => navigation.navigate('LinkDevice')}
        style={{ marginTop: 16, alignItems: 'center' }}
      >
        <Text style={{ color: '#075E54', fontSize: 14 }}>
          Already signed in elsewhere? Link with a code
        </Text>
      </TouchableOpacity>
    </KeyboardAvoidingView>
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
    fontSize: 18,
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
