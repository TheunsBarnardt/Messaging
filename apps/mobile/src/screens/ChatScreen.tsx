import { useEffect, useState, useCallback, useRef } from 'react';
import {
  ActivityIndicator,
  Alert,
  FlatList,
  KeyboardAvoidingView,
  Platform,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';

import { listMessages, upsertMessage } from '../db/repo';
import { useConversationChannel } from '../hooks/useConversationChannel';
import { pickResizeAndUploadImage } from '../media/image_upload';
import { outbox } from '../offline/outbox';
import { useAuthStore } from '../state/auth_store';
import { useSocketStore } from '../state/socket_store';
import type { ScreenProps } from '../navigation/types';
import MediaImage from '../ui/MediaImage';

interface Msg {
  id: string;
  seq: number;
  senderId: string | null;
  body: string | null;
  contentType: string;
  mediaId: string | null;
  insertedAt: Date;
  sendStatus: 'sending' | 'sent' | 'failed';
  mergedAt: Date | null;
}

export default function ChatScreen({ route, navigation }: ScreenProps<'Chat'>) {
  const { conversationId } = route.params;
  const user = useAuthStore((s) => s.user);
  const start = useSocketStore((s) => s.start);
  const { joined } = useConversationChannel(conversationId);
  const [messages, setMessages] = useState<Msg[]>([]);
  const [draft, setDraft] = useState('');
  const listRef = useRef<FlatList<Msg>>(null);

  useEffect(() => {
    start().catch(() => undefined);
  }, [start]);

  useEffect(() => {
    navigation.setOptions({
      headerRight: () => (
        <TouchableOpacity onPress={() => navigation.navigate('GroupInfo', { conversationId })}>
          <Text style={{ color: '#007aff', fontSize: 14, marginRight: 8 }}>Info</Text>
        </TouchableOpacity>
      ),
    });
  }, [navigation, conversationId]);

  const refresh = useCallback(async () => {
    const rows = await listMessages(conversationId, 200);
    setMessages(
      rows.map((m) => ({
        id: m.id,
        seq: m.seq,
        senderId: m.senderId,
        body: m.bodyPlaintext,
        contentType: m.contentType,
        mediaId: m.mediaId,
        insertedAt: m.insertedAt,
        sendStatus: m.sendStatus as Msg['sendStatus'],
        mergedAt: m.mergedAt,
      })),
    );
  }, [conversationId]);

  useEffect(() => {
    refresh();
    // Poll less aggressively now that the channel pushes live updates.
    const t = setInterval(refresh, 1500);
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

  const socket = useSocketStore((s) => s.socket);
  const [attaching, setAttaching] = useState(false);

  const sendImage = useCallback(async () => {
    if (!user || !socket || attaching) return;
    setAttaching(true);
    try {
      const result = await pickResizeAndUploadImage({ conversationId });
      if (!result) return; // user cancelled

      // Insert an optimistic image row so the bubble renders immediately
      // from the local file URI while we wait for the server ack.
      const optimisticId = 'opt-img-' + result.mediaId;
      await upsertMessage(
        {
          id: optimisticId,
          conversation_id: conversationId,
          sender_id: user.id,
          seq: 1_000_000_000,
          content_type: 'image',
          media_id: result.mediaId,
          inserted_at: new Date().toISOString(),
          edited_at: null,
          deleted_at: null,
        },
        'sending',
      );
      refresh();

      const clientMsgId = `${user.id}-img-${Date.now()}`;
      const ch = socket.conversationChannel(conversationId, {});
      await ch.join();
      try {
        await ch.sendMessage({
          body: '',
          client_msg_id: clientMsgId,
          content_type: 'image',
          // @ts-expect-error — protocol's MessageSendRequest is text-only;
          // server accepts media_id (typed in MediaMessageSendRequest).
          media_id: result.mediaId,
        });
      } finally {
        ch.leave();
      }

      // The server's `message:new` broadcast (handled by the live channel
      // hook) will replace the optimistic row.
      refresh();
    } catch (e) {
      Alert.alert('Could not send image', String((e as Error).message));
    } finally {
      setAttaching(false);
    }
  }, [user, socket, conversationId, attaching, refresh]);

  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
      style={styles.container}
      keyboardVerticalOffset={80}
    >
      {!joined ? (
        <View style={styles.connBanner}>
          <Text style={styles.connBannerText}>Connecting…</Text>
        </View>
      ) : null}

      <FlatList
        ref={listRef}
        data={messages}
        keyExtractor={(m) => m.id}
        contentContainerStyle={styles.listContent}
        onContentSizeChange={() => listRef.current?.scrollToEnd({ animated: true })}
        renderItem={({ item }) => {
          const isMine = item.senderId === user?.id;
          const isImage = item.contentType === 'image' && !!item.mediaId;

          return (
            <View>
              <View
                style={[
                  isImage ? styles.imageBubble : styles.bubble,
                  isMine ? styles.bubbleMine : styles.bubbleTheirs,
                ]}
              >
                {isImage ? (
                  <MediaImage mediaId={item.mediaId!} />
                ) : (
                  <Text style={isMine ? styles.bubbleTextMine : styles.bubbleTextTheirs}>
                    {item.body ?? '(empty)'}
                  </Text>
                )}
                {isMine && !isImage ? (
                  <Text style={styles.tick}>
                    {item.sendStatus === 'sending'
                      ? '⌛'
                      : item.sendStatus === 'failed'
                        ? '⚠️'
                        : '✓'}
                  </Text>
                ) : null}
              </View>
              {item.mergedAt ? (
                <Text style={[styles.mergedNote, isMine && styles.mergedNoteMine]}>
                  Merged with version sent from another device
                </Text>
              ) : null}
            </View>
          );
        }}
      />

      <View style={styles.composer}>
        <TouchableOpacity
          style={[styles.attachBtn, attaching && styles.sendBtnDisabled]}
          onPress={sendImage}
          disabled={attaching}
        >
          {attaching ? (
            <ActivityIndicator color="#666" />
          ) : (
            <Text style={styles.attachBtnText}>📷</Text>
          )}
        </TouchableOpacity>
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
  attachBtn: {
    backgroundColor: '#f0f0f0',
    borderRadius: 18,
    paddingHorizontal: 12,
    paddingVertical: 10,
    marginRight: 8,
    minWidth: 44,
    alignItems: 'center',
    justifyContent: 'center',
  },
  attachBtnText: { fontSize: 18 },
  imageBubble: {
    maxWidth: '75%',
    padding: 4,
    borderRadius: 16,
    marginVertical: 3,
    overflow: 'hidden',
  },
  connBanner: {
    backgroundColor: '#fffae6',
    paddingVertical: 4,
    alignItems: 'center',
  },
  connBannerText: { fontSize: 12, color: '#8a6d00' },
  mergedNote: {
    fontSize: 10,
    color: '#888',
    marginTop: -2,
    marginBottom: 4,
    paddingHorizontal: 8,
  },
  mergedNoteMine: { textAlign: 'right' },
});
