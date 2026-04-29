import type { LinkingOptions } from '@react-navigation/native';

import type { RootStackParamList } from './types';

/**
 * Deep-link config — handles `cpfmessenger://invite/<token>` and the
 * Expo dev-client variant `exp+cpf-messenger://invite/<token>`.
 */
export const linking: LinkingOptions<RootStackParamList> = {
  prefixes: ['cpfmessenger://', 'exp+cpf-messenger://'],
  config: {
    screens: {
      InviteRedeem: 'invite/:token',
      Chat: 'chat/:conversationId',
      ChatList: 'chats',
      Settings: 'settings',
    },
  },
};
