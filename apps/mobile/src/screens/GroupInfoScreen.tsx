import { useEffect, useState, useCallback } from 'react';
import {
  ActivityIndicator,
  Alert,
  ScrollView,
  Share,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';

import type { Group, Member } from '@messaging/protocol';

import { replaceMembers } from '../db/repo';
import { getApiClient, useAuthStore } from '../state/auth_store';
import type { ScreenProps } from '../navigation/types';

export default function GroupInfoScreen({ route, navigation }: ScreenProps<'GroupInfo'>) {
  const { conversationId } = route.params;
  const me = useAuthStore((s) => s.user);
  const [group, setGroup] = useState<Group | null>(null);
  const [members, setMembers] = useState<Member[]>([]);
  const [loading, setLoading] = useState(true);
  const [name, setName] = useState('');
  const [savingName, setSavingName] = useState(false);
  const [creatingInvite, setCreatingInvite] = useState(false);

  const myRole = members.find((m) => m.user_id === me?.id)?.role ?? null;
  const isAdmin = myRole === 'owner' || myRole === 'admin';

  const refresh = useCallback(async () => {
    try {
      const res = await getApiClient().getGroup(conversationId);
      setGroup(res.group);
      setMembers(res.members);
      setName(res.group.name ?? '');
      await replaceMembers(conversationId, res.members);
    } catch (e) {
      console.warn('getGroup failed', e);
    } finally {
      setLoading(false);
    }
  }, [conversationId]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const saveName = async () => {
    if (!group || name.trim() === (group.name ?? '')) return;
    setSavingName(true);
    try {
      const res = await getApiClient().updateGroup(conversationId, { name: name.trim() });
      setGroup(res.group);
    } catch (e) {
      Alert.alert('Could not rename', String((e as Error).message));
    } finally {
      setSavingName(false);
    }
  };

  const createInvite = async () => {
    setCreatingInvite(true);
    try {
      const res = await getApiClient().createInvite(conversationId);
      const url = `cpfmessenger://invite/${res.invite.token}`;
      await Share.share({ message: `Join my group on CPF Messenger: ${url}` });
    } catch (e) {
      Alert.alert('Could not create invite', String((e as Error).message));
    } finally {
      setCreatingInvite(false);
    }
  };

  const promote = async (userId: string, role: 'admin' | 'member') => {
    try {
      await getApiClient().changeGroupRole(conversationId, userId, role);
      await refresh();
    } catch (e) {
      Alert.alert('Could not change role', String((e as Error).message));
    }
  };

  const remove = async (userId: string) => {
    Alert.alert('Remove member?', 'They will no longer see new messages.', [
      { text: 'Cancel', style: 'cancel' },
      {
        text: 'Remove',
        style: 'destructive',
        onPress: async () => {
          try {
            await getApiClient().removeGroupMember(conversationId, userId);
            await refresh();
          } catch (e) {
            Alert.alert('Could not remove', String((e as Error).message));
          }
        },
      },
    ]);
  };

  const leave = async () => {
    if (!me) return;
    Alert.alert('Leave group?', 'You will lose access to all future messages.', [
      { text: 'Cancel', style: 'cancel' },
      {
        text: 'Leave',
        style: 'destructive',
        onPress: async () => {
          try {
            await getApiClient().removeGroupMember(conversationId, me.id);
            navigation.popToTop();
          } catch (e) {
            Alert.alert('Could not leave', String((e as Error).message));
          }
        },
      },
    ]);
  };

  if (loading) {
    return (
      <View style={styles.loading}>
        <ActivityIndicator />
      </View>
    );
  }

  if (!group) {
    return (
      <View style={styles.loading}>
        <Text>Group not found.</Text>
      </View>
    );
  }

  return (
    <ScrollView style={styles.container} contentContainerStyle={{ padding: 16 }}>
      <Text style={styles.section}>Name</Text>
      <View style={styles.row}>
        <TextInput
          style={styles.nameInput}
          value={name}
          onChangeText={setName}
          editable={isAdmin && !savingName}
        />
        {isAdmin ? (
          <TouchableOpacity
            style={styles.smallBtn}
            onPress={saveName}
            disabled={savingName || name.trim() === (group.name ?? '')}
          >
            <Text style={styles.smallBtnText}>{savingName ? '…' : 'Save'}</Text>
          </TouchableOpacity>
        ) : null}
      </View>

      <Text style={[styles.section, { marginTop: 24 }]}>Members ({members.length})</Text>
      {members.map((m) => (
        <View key={m.user_id} style={styles.memberRow}>
          <View style={{ flex: 1 }}>
            <Text style={styles.memberId}>{m.user_id === me?.id ? 'You' : shortId(m.user_id)}</Text>
            <Text style={styles.memberRole}>{m.role}</Text>
          </View>
          {isAdmin && m.user_id !== me?.id && m.role !== 'owner' ? (
            <View style={{ flexDirection: 'row' }}>
              {m.role === 'member' ? (
                <TouchableOpacity
                  style={styles.smallBtn}
                  onPress={() => promote(m.user_id, 'admin')}
                >
                  <Text style={styles.smallBtnText}>Promote</Text>
                </TouchableOpacity>
              ) : (
                <TouchableOpacity
                  style={styles.smallBtn}
                  onPress={() => promote(m.user_id, 'member')}
                >
                  <Text style={styles.smallBtnText}>Demote</Text>
                </TouchableOpacity>
              )}
              <TouchableOpacity
                style={[styles.smallBtn, styles.danger]}
                onPress={() => remove(m.user_id)}
              >
                <Text style={[styles.smallBtnText, { color: '#c00' }]}>Remove</Text>
              </TouchableOpacity>
            </View>
          ) : null}
        </View>
      ))}

      {isAdmin ? (
        <TouchableOpacity
          style={[styles.bigBtn, creatingInvite && styles.buttonDisabled]}
          onPress={createInvite}
          disabled={creatingInvite}
        >
          {creatingInvite ? (
            <ActivityIndicator color="#fff" />
          ) : (
            <Text style={styles.bigBtnText}>Generate invite link</Text>
          )}
        </TouchableOpacity>
      ) : null}

      <TouchableOpacity style={[styles.bigBtn, styles.dangerBig]} onPress={leave}>
        <Text style={[styles.bigBtnText, { color: '#fff' }]}>Leave group</Text>
      </TouchableOpacity>
    </ScrollView>
  );
}

function shortId(id: string) {
  return id.length > 12 ? id.slice(0, 8) + '…' + id.slice(-4) : id;
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#fff' },
  loading: { flex: 1, alignItems: 'center', justifyContent: 'center' },
  section: { fontSize: 12, color: '#888', textTransform: 'uppercase', marginBottom: 6 },
  row: { flexDirection: 'row', alignItems: 'center' },
  nameInput: {
    flex: 1,
    borderWidth: 1,
    borderColor: '#ddd',
    borderRadius: 8,
    paddingHorizontal: 10,
    paddingVertical: 10,
    fontSize: 15,
  },
  memberRow: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingVertical: 10,
    borderBottomColor: '#eee',
    borderBottomWidth: 1,
  },
  memberId: { fontSize: 14, fontWeight: '500' },
  memberRole: { fontSize: 12, color: '#888', marginTop: 2 },
  smallBtn: {
    paddingHorizontal: 10,
    paddingVertical: 6,
    backgroundColor: '#f0f0f0',
    borderRadius: 6,
    marginLeft: 6,
  },
  smallBtnText: { fontSize: 12, color: '#222' },
  danger: { backgroundColor: '#fee' },
  bigBtn: {
    backgroundColor: '#007aff',
    borderRadius: 10,
    paddingVertical: 14,
    alignItems: 'center',
    marginTop: 24,
  },
  buttonDisabled: { opacity: 0.6 },
  bigBtnText: { color: '#fff', fontWeight: '600' },
  dangerBig: { backgroundColor: '#c00', marginTop: 12 },
});
