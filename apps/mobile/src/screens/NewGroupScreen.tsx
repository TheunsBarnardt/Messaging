import { useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  KeyboardAvoidingView,
  Platform,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
} from 'react-native';

import { ApiClientError } from '../api/client';
import { upsertConversation } from '../db/repo';
import { getApiClient } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function NewGroupScreen({ navigation }: ScreenProps<'NewGroup'>) {
  const [name, setName] = useState('');
  const [memberIdsRaw, setMemberIdsRaw] = useState('');
  const [busy, setBusy] = useState(false);

  const create = async () => {
    if (busy) return;
    if (!name.trim()) {
      Alert.alert('Name required', 'Give your group a name.');
      return;
    }

    const member_ids = memberIdsRaw
      .split(/[\s,]+/)
      .map((s) => s.trim())
      .filter((s) => s.length > 0);

    setBusy(true);
    try {
      const res = await getApiClient().createGroup({ name: name.trim(), member_ids });
      await upsertConversation(res.group);
      navigation.replace('Chat', {
        conversationId: res.group.id,
        title: res.group.name ?? 'Group',
      });
    } catch (err) {
      if (err instanceof ApiClientError) {
        Alert.alert('Could not create group', err.body?.error?.message ?? `HTTP ${err.status}`);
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
      <ScrollView contentContainerStyle={styles.scroll}>
        <Text style={styles.label}>Group name</Text>
        <TextInput
          style={styles.input}
          value={name}
          onChangeText={setName}
          placeholder="Best friends"
          editable={!busy}
        />

        <Text style={[styles.label, { marginTop: 16 }]}>Member user IDs</Text>
        <Text style={styles.hint}>
          Comma- or space-separated UUIDs. (Phone-number lookup lands in a follow-up.)
        </Text>
        <TextInput
          style={[styles.input, styles.multiline]}
          value={memberIdsRaw}
          onChangeText={setMemberIdsRaw}
          placeholder="aaaa-...-1, bbbb-...-2"
          editable={!busy}
          multiline
          autoCapitalize="none"
          autoCorrect={false}
        />

        <TouchableOpacity
          style={[styles.button, busy && styles.buttonDisabled]}
          onPress={create}
          disabled={busy}
        >
          {busy ? (
            <ActivityIndicator color="#fff" />
          ) : (
            <Text style={styles.buttonText}>Create group</Text>
          )}
        </TouchableOpacity>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#fff' },
  scroll: { padding: 24 },
  label: { fontSize: 14, color: '#444', marginBottom: 6 },
  hint: { fontSize: 12, color: '#888', marginBottom: 6 },
  input: {
    borderWidth: 1,
    borderColor: '#ccc',
    borderRadius: 8,
    paddingHorizontal: 12,
    paddingVertical: 12,
    fontSize: 15,
  },
  multiline: { minHeight: 80, textAlignVertical: 'top' },
  button: {
    backgroundColor: '#007aff',
    borderRadius: 8,
    paddingVertical: 14,
    alignItems: 'center',
    marginTop: 24,
  },
  buttonDisabled: { opacity: 0.6 },
  buttonText: { color: '#fff', fontSize: 16, fontWeight: '600' },
});
