import { NavigationContainer } from '@react-navigation/native';
import { createNativeStackNavigator } from '@react-navigation/native-stack';

import { useAuthStore } from '../state/auth_store';
import type { RootStackParamList } from './types';
import { linking } from './linking';

import SplashScreen from '../screens/SplashScreen';
import PhoneEntryScreen from '../screens/PhoneEntryScreen';
import OtpEntryScreen from '../screens/OtpEntryScreen';
import ChatListScreen from '../screens/ChatListScreen';
import ChatScreen from '../screens/ChatScreen';
import ProfileScreen from '../screens/ProfileScreen';
import SettingsScreen from '../screens/SettingsScreen';
import NewGroupScreen from '../screens/NewGroupScreen';
import GroupInfoScreen from '../screens/GroupInfoScreen';
import InviteRedeemScreen from '../screens/InviteRedeemScreen';
import DevicesScreen from '../screens/DevicesScreen';
import LinkDeviceScreen from '../screens/LinkDeviceScreen';

const Stack = createNativeStackNavigator<RootStackParamList>();

export default function RootNavigator() {
  const status = useAuthStore((s) => s.status);

  return (
    <NavigationContainer linking={linking}>
      <Stack.Navigator>
        {status === 'unknown' ? (
          <Stack.Screen name="Splash" component={SplashScreen} options={{ headerShown: false }} />
        ) : status === 'unauthenticated' ? (
          <>
            <Stack.Screen
              name="PhoneEntry"
              component={PhoneEntryScreen}
              options={{ title: 'Sign in' }}
            />
            <Stack.Screen
              name="OtpEntry"
              component={OtpEntryScreen}
              options={{ title: 'Verify' }}
            />
            <Stack.Screen
              name="LinkDevice"
              component={LinkDeviceScreen}
              options={{ title: 'Link device' }}
            />
          </>
        ) : (
          <>
            <Stack.Screen name="ChatList" component={ChatListScreen} options={{ title: 'Chats' }} />
            <Stack.Screen
              name="Chat"
              component={ChatScreen}
              options={({ route }) => ({ title: route.params.title ?? 'Chat' })}
            />
            <Stack.Screen
              name="NewGroup"
              component={NewGroupScreen}
              options={{ title: 'New group' }}
            />
            <Stack.Screen
              name="GroupInfo"
              component={GroupInfoScreen}
              options={{ title: 'Group info' }}
            />
            <Stack.Screen
              name="InviteRedeem"
              component={InviteRedeemScreen}
              options={{ title: 'Join group' }}
            />
            <Stack.Screen name="Profile" component={ProfileScreen} options={{ title: 'Profile' }} />
            <Stack.Screen
              name="Settings"
              component={SettingsScreen}
              options={{ title: 'Settings' }}
            />
            <Stack.Screen
              name="Devices"
              component={DevicesScreen}
              options={{ title: 'Linked devices' }}
            />
          </>
        )}
      </Stack.Navigator>
    </NavigationContainer>
  );
}
