import Constants from 'expo-constants';

const extra = (Constants.expoConfig?.extra ?? {}) as { apiUrl?: string; wsUrl?: string };

export const API_URL = process.env.EXPO_PUBLIC_API_URL ?? extra.apiUrl ?? 'http://10.0.2.2:4000';

export const WS_URL = process.env.EXPO_PUBLIC_WS_URL ?? extra.wsUrl ?? 'ws://10.0.2.2:4000/socket';
