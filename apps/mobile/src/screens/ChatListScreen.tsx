import { useEffect, useState, useCallback } from 'react';
import { FlatList, RefreshControl, StyleSheet, Text, TouchableOpacity, View } from 'react-native';

import { listConversations } from '../db/repo';
import { useSocketStore } from '../state/socket_store';
import { useAuthStore } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

interface Row {
  id: string;
  type: 'direct' | 'group';
  name: string | null;
  lastMessageAt: Date | null;
  unreadCount: number;
}

export default function ChatListScreen({ navigation }: ScreenProps<'ChatList'>) {
  const start = useSocketStore((s) => s.start);
  const connection = useSocketStore((s) => s.connection);
  const user = useAuthStore((s) => s.user);
  const [rows, setRows] = useState<Row[]>([]);
  const [refreshing, setRefreshing] = useState(false);

  useEffect(() => {
    start().catch((e) => console.warn('socket.start failed', e));
  }, [start]);

  const refresh = useCallback(async () => {
    setRefreshing(true);
    const items = await listConversations();
    setRows(
      items.map((c) => ({
        id: c.id,
        type: c.type as 'direct' | 'group',
        name: c.name,
        lastMessageAt: c.lastMessageAt,
        unreadCount: c.unreadCount,
      })),
    );
    setRefreshing(false);
  }, []);

  useEffect(() => {
    refresh();
    const t = setInterval(refresh, 1500);
    return () => clearInterval(t);
  }, [refresh]);

  return (
    <View style={styles.container}>
      <View style={styles.statusBar}>
        <Text style={styles.statusText}>
          {connection === 'open'
            ? '● Online'
            : connection === 'connecting'
              ? '○ Connecting…'
              : '○ Offline'}
        </Text>
        <View style={{ flexDirection: 'row' }}>
          <TouchableOpacity onPress={() => navigation.navigate('NewGroup')}>
            <Text style={[styles.linkText, { marginRight: 16 }]}>New group</Text>
          </TouchableOpacity>
          <TouchableOpacity onPress={() => navigation.navigate('Settings')}>
            <Text style={styles.linkText}>Settings</Text>
          </TouchableOpacity>
        </View>
      </View>

      {rows.length === 0 && !refreshing ? (
        <View style={styles.empty}>
          <Text style={styles.emptyText}>No conversations yet.</Text>
          <Text style={styles.emptyHint}>{user ? `Signed in as ${user.phone_e164}` : ''}</Text>
        </View>
      ) : (
        <FlatList
          data={rows}
          keyExtractor={(r) => r.id}
          refreshControl={<RefreshControl refreshing={refreshing} onRefresh={refresh} />}
          renderItem={({ item }) => (
            <TouchableOpacity
              style={styles.row}
              onPress={() =>
                navigation.navigate('Chat', {
                  conversationId: item.id,
                  title: item.name ?? (item.type === 'direct' ? 'Direct' : 'Group'),
                })
              }
            >
              <View style={styles.rowMain}>
                <Text style={styles.rowTitle}>
                  {item.name ?? (item.type === 'direct' ? 'Direct chat' : 'Group')}
                </Text>
                <Text style={styles.rowSubtitle}>
                  {item.lastMessageAt ? item.lastMessageAt.toLocaleString() : 'No messages'}
                </Text>
              </View>
              {item.unreadCount > 0 ? (
                <View style={styles.badge}>
                  <Text style={styles.badgeText}>{item.unreadCount}</Text>
                </View>
              ) : null}
            </TouchableOpacity>
          )}
        />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#fff' },
  statusBar: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    paddingHorizontal: 16,
    paddingVertical: 8,
    backgroundColor: '#f5f5f5',
  },
  statusText: { fontSize: 12, color: '#444' },
  linkText: { fontSize: 12, color: '#007aff' },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingHorizontal: 16,
    paddingVertical: 14,
    borderBottomColor: '#eee',
    borderBottomWidth: 1,
  },
  rowMain: { flex: 1 },
  rowTitle: { fontSize: 16, fontWeight: '500' },
  rowSubtitle: { fontSize: 12, color: '#888', marginTop: 2 },
  badge: {
    backgroundColor: '#007aff',
    minWidth: 24,
    height: 24,
    borderRadius: 12,
    paddingHorizontal: 6,
    alignItems: 'center',
    justifyContent: 'center',
  },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '600' },
  empty: { flex: 1, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 32 },
  emptyText: { fontSize: 16, color: '#666' },
  emptyHint: { fontSize: 12, color: '#aaa', marginTop: 8 },
});
