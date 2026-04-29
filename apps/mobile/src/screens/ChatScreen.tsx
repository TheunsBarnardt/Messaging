import { useEffect, useState, useCallback, useRef } from 'react';
import {
  FlatList,
  KeyboardAvoidingView,
  Platform,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';

import { listMessages } from '../db/repo';
import { outbox } from '../offline/outbox';
import { useAuthStore } from '../state/auth_store';
import { useSocketStore } from '../state/socket_store';
import type { ScreenProps } from '../navigation/types';

interface Msg {
  id: string;
  seq: number;
  senderId: string | null;
  body: string | null;
  insertedAt: Date;
  sendStatus: 'sending' | 'sent' | 'failed';
}

export default function ChatScreen({ route }: ScreenProps<'Chat'>) {
  const { conversationId } = route.params;
  const user = useAuthStore((s) => s.user);
  const start = useSocketStore((s) => s.start);
  const [messages, setMessages] = useState<Msg[]>([]);
  const [draft, setDraft] = useState('');
  const listRef = useRef<FlatList<Msg>>(null);

  useEffect(() => {
    start().catch(() => undefined);
  }, [start]);

  const refresh = useCallback(async () => {
    const rows = await listMessages(conversationId, 200);
    setMessages(
      rows.map((m) => ({
        id: m.id,
        seq: m.seq,
        senderId: m.senderId,
        body: m.bodyPlaintext,
        insertedAt: m.insertedAt,
        sendStatus: m.sendStatus as Msg['sendStatus'],
      })),
    );
  }, [conversationId]);

  useEffect(() => {
    refresh();
    const t = setInterval(refresh, 750);
    return () => clearInterval(t);
  }, [refresh]);

  const send = useCallback(async () => {
    if (!user || !draft.trim()) return;
    const body = draft.trim();
    setDraft('');
    const clientMsgId = `${user.id}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;

    await outbox.enqueue({
      clientMsgId,
      conversationId,
      senderId: user.id,
      body,
    });

    refresh();
  }, [draft, conversationId, user, refresh]);

  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
      style={styles.container}
      keyboardVerticalOffset={80}
    >
      <FlatList
        ref={listRef}
        data={messages}
        keyExtractor={(m) => m.id}
        contentContainerStyle={styles.listContent}
        onContentSizeChange={() => listRef.current?.scrollToEnd({ animated: true })}
        renderItem={({ item }) => {
          const isMine = item.senderId === user?.id;
          return (
            <View style={[styles.bubble, isMine ? styles.bubbleMine : styles.bubbleTheirs]}>
              <Text style={isMine ? styles.bubbleTextMine : styles.bubbleTextTheirs}>
                {item.body ?? '(empty)'}
              </Text>
              {isMine ? (
                <Text style={styles.tick}>
                  {item.sendStatus === 'sending' ? '⌛' : item.sendStatus === 'failed' ? '⚠️' : '✓'}
                </Text>
              ) : null}
            </View>
          );
        }}
      />

      <View style={styles.composer}>
        <TextInput
          style={styles.input}
          value={draft}
          onChangeText={setDraft}
          placeholder="Message"
          multiline
          returnKeyType="default"
        />
        <TouchableOpacity
          style={[styles.sendBtn, !draft.trim() && styles.sendBtnDisabled]}
          onPress={send}
          disabled={!draft.trim()}
        >
          <Text style={styles.sendBtnText}>Send</Text>
        </TouchableOpacity>
      </View>
    </KeyboardAvoidingView>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#fff' },
  listContent: { paddingVertical: 12, paddingHorizontal: 12 },
  bubble: {
    maxWidth: '75%',
    paddingHorizontal: 12,
    paddingVertical: 8,
    borderRadius: 16,
    marginVertical: 3,
    flexDirection: 'row',
    alignItems: 'flex-end',
  },
  bubbleMine: {
    alignSelf: 'flex-end',
    backgroundColor: '#007aff',
  },
  bubbleTheirs: {
    alignSelf: 'flex-start',
    backgroundColor: '#eee',
  },
  bubbleTextMine: { color: '#fff', flexShrink: 1 },
  bubbleTextTheirs: { color: '#222', flexShrink: 1 },
  tick: { color: '#fff', marginLeft: 6, fontSize: 12 },
  composer: {
    flexDirection: 'row',
    paddingHorizontal: 12,
    paddingVertical: 8,
    borderTopWidth: 1,
    borderTopColor: '#eee',
    alignItems: 'flex-end',
  },
  input: {
    flex: 1,
    borderWidth: 1,
    borderColor: '#ddd',
    borderRadius: 18,
    paddingHorizontal: 12,
    paddingVertical: 8,
    maxHeight: 100,
    fontSize: 15,
  },
  sendBtn: {
    backgroundColor: '#007aff',
    borderRadius: 18,
    paddingHorizontal: 16,
    paddingVertical: 10,
    marginLeft: 8,
  },
  sendBtnDisabled: { opacity: 0.5 },
  sendBtnText: { color: '#fff', fontWeight: '600' },
});
