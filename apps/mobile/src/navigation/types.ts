import type { NativeStackScreenProps } from '@react-navigation/native-stack';

export type RootStackParamList = {
  Splash: undefined;
  PhoneEntry: undefined;
  OtpEntry: { phone: string };
  ChatList: undefined;
  Chat: { conversationId: string; title?: string };
  Profile: undefined;
  Settings: undefined;
};

export type ScreenProps<T extends keyof RootStackParamList> = NativeStackScreenProps<
  RootStackParamList,
  T
>;
