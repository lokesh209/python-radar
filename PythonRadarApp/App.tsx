import React from 'react';
import { StatusBar } from 'expo-status-bar';
import { NavigationContainer, DarkTheme } from '@react-navigation/native';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { Feather } from '@expo/vector-icons';

// Screen Imports
import MapScreen from './src/screens/MapScreen';
import ArchiveScreen from './src/screens/ArchiveScreen';
import DownloadsScreen from './src/screens/DownloadsScreen';
import SettingsScreen from './src/screens/SettingsScreen';
import LoginScreen from './src/screens/LoginScreen';
import SignupScreen from './src/screens/SignupScreen';
import Mapbox from '@rnmapbox/maps';
import { DownloadProvider } from './src/context/DownloadContext';
import { AuthProvider, useAuth } from './src/context/AuthContext';

// Initialize Mapbox with the user's Public Map Token
const MAPBOX_TOKEN = process.env.EXPO_PUBLIC_MAPBOX_TOKEN || 'YOUR_MAPBOX_PUBLIC_TOKEN_HERE';
Mapbox.setAccessToken(MAPBOX_TOKEN);

const Tab = createBottomTabNavigator();
const Stack = createNativeStackNavigator();

const PythonRadarTheme = {
    ...DarkTheme,
    colors: {
        ...DarkTheme.colors,
        primary: '#4ade80',
        background: '#121212',
        card: '#1a1b1e',
        text: '#ffffff',
        border: '#27272a',
    },
};

function MainTabs() {
    return (
        <Tab.Navigator
            id="mainTabs"
            screenOptions={({ route }) => ({
                headerShown: false,
                tabBarStyle: {
                    backgroundColor: '#1a1b1e',
                    borderTopColor: '#27272a',
                    height: 90,
                    paddingBottom: 30,
                    paddingTop: 10,
                },
                tabBarActiveTintColor: '#4ade80',
                tabBarInactiveTintColor: '#a1a1aa',
                tabBarIcon: ({ color, size }) => {
                    let iconName = 'map';
                    if (route.name === 'Map') iconName = 'map';
                    if (route.name === 'Archive') iconName = 'archive';
                    if (route.name === 'Downloads') iconName = 'download';
                    if (route.name === 'Settings') iconName = 'settings';

                    return <Feather name={iconName as any} size={24} color={color} />;
                },
            })}
        >
            <Tab.Screen name="Map" component={MapScreen} />
            <Tab.Screen name="Archive" component={ArchiveScreen} />
            <Tab.Screen name="Downloads" component={DownloadsScreen} />
            <Tab.Screen name="Settings" component={SettingsScreen} />
        </Tab.Navigator>
    );
}

function AppNavigator() {
    const { isAuthenticated } = useAuth();

    return (
        <Stack.Navigator id="authStack" screenOptions={{ headerShown: false, animation: 'fade' }}>
            {isAuthenticated ? (
                <Stack.Screen name="Main" component={MainTabs} />
            ) : (
                <>
                    <Stack.Screen name="Login" component={LoginScreen} />
                    <Stack.Screen name="Signup" component={SignupScreen} options={{ animation: 'slide_from_right' }} />
                </>
            )}
        </Stack.Navigator>
    );
}

export default function App() {
    return (
        <AuthProvider>
            <DownloadProvider>
                <NavigationContainer theme={PythonRadarTheme}>
                    <StatusBar style="light" />
                    <AppNavigator />
                </NavigationContainer>
            </DownloadProvider>
        </AuthProvider>
    );
}
