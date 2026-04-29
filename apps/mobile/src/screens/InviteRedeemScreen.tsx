import { useEffect, useState } from 'react';
import { ActivityIndicator, StyleSheet, Text, TouchableOpacity, View } from 'react-native';

import { ApiClientError } from '../api/client';
import { upsertConversation } from '../db/repo';
import { getApiClient } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function InviteRedeemScreen({ route, navigation }: ScreenProps<'InviteRedeem'>) {
  const { token } = route.params;
  const [busy, setBusy] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const res = await getApiClient().redeemInvite(token);
        if (cancelled) return;
        await upsertConversation(res.group);
        navigation.replace('Chat', {
          conversationId: res.group.id,
          title: res.group.name ?? 'Group',
        });
      } catch (err) {
        if (cancelled) return;
        if (err instanceof ApiClientError) {
          if (err.status === 404) setError('Invite not found.');
          else if (err.status === 410) setError('Invite has expired or been revoked.');
          else setError(err.body?.error?.message ?? `HTTP ${err.status}`);
        } else {
          setError(String((err as Error).message));
        }
      } finally {
        if (!cancelled) setBusy(false);
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [token, navigation]);

  return (
    <View style={styles.container}>
      {busy ? (
        <>
          <ActivityIndicator />
          <Text style={styles.body}>Joining group…</Text>
        </>
      ) : error ? (
        <>
          <Text style={styles.error}>{error}</Text>
          <TouchableOpacity style={styles.button} onPress={() => navigation.replace('ChatList')}>
            <Text style={styles.buttonText}>Back to chats</Text>
          </TouchableOpacity>
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 24,
    backgroundColor: '#fff',
  },
  body: { fontSize: 14, color: '#444', marginTop: 16 },
  error: { fontSize: 14, color: '#c00', textAlign: 'center', marginBottom: 16 },
  button: {
    backgroundColor: '#007aff',
    borderRadius: 8,
    paddingHorizontal: 24,
    paddingVertical: 12,
  },
  buttonText: { color: '#fff', fontWeight: '600' },
});
