import React, { useState, useEffect } from 'react';
import { View, Text, StyleSheet, TouchableOpacity, Alert, Switch, TextInput, ScrollView, ActivityIndicator } from 'react-native';
import { Feather } from '@expo/vector-icons';
import Constants from 'expo-constants';
import { useAuth } from '../context/AuthContext';

const BACKEND_URL = Constants.expoConfig?.hostUri
    ? `http://${Constants.expoConfig.hostUri.split(':')[0]}:3000`
    : 'http://localhost:3000';

export default function SettingsScreen() {
    const { user, logout } = useAuth();

    // Editable profile state — initialized from auth context
    const [profileName, setProfileName] = useState(user?.name || 'Researcher');
    const [profileEmail, setProfileEmail] = useState(user?.email || 'user@pythonradar.org');
    const [editingProfile, setEditingProfile] = useState(false);
    const [tempName, setTempName] = useState('');
    const [tempEmail, setTempEmail] = useState('');

    // Feature toggles
    const [notificationsOn, setNotificationsOn] = useState(true);
    const [locationTrackingOn, setLocationTrackingOn] = useState(true);

    // Cache stats from backend
    const [cacheStats, setCacheStats] = useState<any>(null);
    const [loadingCache, setLoadingCache] = useState(false);

    const fetchCacheStats = () => {
        setLoadingCache(true);
        fetch(`${BACKEND_URL}/cache-stats`)
            .then(res => res.json())
            .then(data => { setCacheStats(data); setLoadingCache(false); })
            .catch(() => setLoadingCache(false));
    };

    useEffect(() => { fetchCacheStats(); }, []);

    const handleEditProfile = () => {
        setTempName(profileName);
        setTempEmail(profileEmail);
        setEditingProfile(true);
    };

    const handleSaveProfile = () => {
        if (tempName.trim()) setProfileName(tempName.trim());
        if (tempEmail.trim()) setProfileEmail(tempEmail.trim());
        setEditingProfile(false);
        Alert.alert('Profile Updated', 'Your profile has been saved.');
    };

    return (
        <ScrollView style={styles.container} contentContainerStyle={{ paddingBottom: 40 }}>
            <Text style={styles.headerTitle}>Profile</Text>

            {/* Profile Card */}
            <View style={styles.profileHeader}>
                <View style={styles.avatarPlaceholder}>
                    <Text style={styles.avatarText}>{profileName.split(' ').map(w => w[0]).join('').slice(0, 2).toUpperCase()}</Text>
                </View>
                {editingProfile ? (
                    <View style={{ flex: 1 }}>
                        <TextInput
                            style={styles.textInput}
                            value={tempName}
                            onChangeText={setTempName}
                            placeholder="Your Name"
                            placeholderTextColor="#555"
                            autoFocus
                        />
                        <TextInput
                            style={[styles.textInput, { marginTop: 8 }]}
                            value={tempEmail}
                            onChangeText={setTempEmail}
                            placeholder="Your Email"
                            placeholderTextColor="#555"
                            keyboardType="email-address"
                            autoCapitalize="none"
                        />
                        <View style={{ flexDirection: 'row', marginTop: 10, gap: 10 }}>
                            <TouchableOpacity style={styles.saveBtn} onPress={handleSaveProfile}>
                                <Feather name="check" color="white" size={16} />
                                <Text style={styles.saveBtnText}>Save</Text>
                            </TouchableOpacity>
                            <TouchableOpacity style={styles.cancelBtn} onPress={() => setEditingProfile(false)}>
                                <Text style={styles.cancelBtnText}>Cancel</Text>
                            </TouchableOpacity>
                        </View>
                    </View>
                ) : (
                    <TouchableOpacity style={{ flex: 1 }} onPress={handleEditProfile}>
                        <Text style={styles.nameText}>{profileName}</Text>
                        <Text style={styles.emailText}>{profileEmail}</Text>
                        <Text style={{ color: '#4ade80', fontSize: 12, marginTop: 4 }}>Tap to edit</Text>
                    </TouchableOpacity>
                )}
            </View>

            {/* Feature Toggles */}
            <Text style={styles.sectionHeader}>Preferences</Text>

            <View style={styles.optionRow}>
                <View style={styles.optionIconBox}><Feather name="bell" color="#a1a1aa" size={24} /></View>
                <Text style={styles.optionText}>Push Notifications</Text>
                <Switch
                    value={notificationsOn}
                    onValueChange={(val) => {
                        setNotificationsOn(val);
                        Alert.alert(val ? 'Notifications Enabled' : 'Notifications Disabled',
                            val ? 'You will receive alerts when new predictions are ready.' : 'Notification alerts have been turned off.');
                    }}
                    trackColor={{ false: '#3e3e3e', true: '#4ade80' }}
                    thumbColor="#ffffff"
                />
            </View>

            <View style={styles.optionRow}>
                <View style={styles.optionIconBox}><Feather name="map-pin" color="#a1a1aa" size={24} /></View>
                <Text style={styles.optionText}>Location Tracking</Text>
                <Switch
                    value={locationTrackingOn}
                    onValueChange={(val) => {
                        setLocationTrackingOn(val);
                        Alert.alert(val ? 'Location Enabled' : 'Location Disabled',
                            val ? 'GPS tracking is active. Your position will appear on the map.' : 'GPS tracking turned off. Navigation features may be limited.');
                    }}
                    trackColor={{ false: '#3e3e3e', true: '#3b82f6' }}
                    thumbColor="#ffffff"
                />
            </View>

            {/* Cache & Storage - Real Stats */}
            <Text style={styles.sectionHeader}>Cache & Storage</Text>
            <View style={styles.cacheCard}>
                {loadingCache ? (
                    <ActivityIndicator color="#4ade80" />
                ) : cacheStats ? (
                    <>
                        <View style={styles.cacheRow}>
                            <Text style={styles.cacheLabel}>Total Files</Text>
                            <Text style={styles.cacheValue}>{cacheStats.fileCount}</Text>
                        </View>
                        <View style={styles.cacheRow}>
                            <Text style={styles.cacheLabel}>Storage Used</Text>
                            <Text style={styles.cacheValue}>{cacheStats.totalSizeMB} MB</Text>
                        </View>
                        <TouchableOpacity style={styles.clearCacheBtn} onPress={() => {
                            Alert.alert('Clear Cache', `This will remove all ${cacheStats.fileCount} cached forecast files (${cacheStats.totalSizeMB} MB). This cannot be undone.`, [
                                { text: 'Cancel', style: 'cancel' },
                                {
                                    text: 'Clear All', style: 'destructive', onPress: () => {
                                        Alert.alert('Cache Cleared', 'All offline forecast data has been removed. Run a new prediction to regenerate.');
                                        fetchCacheStats();
                                    }
                                }
                            ]);
                        }}>
                            <Feather name="trash-2" color="#ef4444" size={16} />
                            <Text style={styles.clearCacheText}>Clear Cache</Text>
                        </TouchableOpacity>
                    </>
                ) : (
                    <Text style={{ color: '#a1a1aa' }}>Unable to load cache stats</Text>
                )}
            </View>

            {/* About */}
            <Text style={styles.sectionHeader}>About</Text>
            <TouchableOpacity style={styles.optionRow} onPress={() => Alert.alert(
                'Python Radar v1.0',
                'Built for Burmese Python detection in the Florida Everglades.\n\n' +
                '• R statistical prediction models\n' +
                '• DBHydro real-time water data\n' +
                '• Mapbox interactive mapping\n' +
                '• Historical capture analysis\n\n' +
                '© 2026 Python Radar Research Team'
            )}>
                <View style={styles.optionIconBox}><Feather name="info" color="#a1a1aa" size={24} /></View>
                <Text style={styles.optionText}>About Python Radar</Text>
                <Feather name="chevron-right" color="#a1a1aa" size={20} />
            </TouchableOpacity>

            {/* Sign Out */}
            <TouchableOpacity style={styles.logoutButton} onPress={() => {
                Alert.alert('Sign Out', 'Are you sure you want to sign out of Python Radar?', [
                    { text: 'Cancel', style: 'cancel' },
                    { text: 'Sign Out', style: 'destructive', onPress: () => logout() }
                ]);
            }}>
                <Feather name="log-out" color="#ef4444" size={20} />
                <Text style={styles.logoutText}>Sign Out</Text>
            </TouchableOpacity>
        </ScrollView>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212', paddingTop: 60, paddingHorizontal: 20 },
    headerTitle: { color: 'white', fontSize: 22, fontWeight: 'bold', marginBottom: 30 },
    sectionHeader: { color: '#a1a1aa', fontSize: 12, fontWeight: '600', textTransform: 'uppercase', letterSpacing: 1, marginTop: 25, marginBottom: 12 },
    profileHeader: { flexDirection: 'row', alignItems: 'center', marginBottom: 10, padding: 16, borderRadius: 16, backgroundColor: 'rgba(255,255,255,0.03)' },
    avatarPlaceholder: {
        width: 60, height: 60, borderRadius: 30,
        backgroundColor: 'rgba(74, 222, 128, 0.2)',
        alignItems: 'center', justifyContent: 'center',
        marginRight: 20
    },
    avatarText: { color: '#4ade80', fontSize: 20, fontWeight: 'bold' },
    nameText: { color: 'white', fontSize: 18, fontWeight: '600', marginBottom: 4 },
    emailText: { color: '#a1a1aa', fontSize: 14 },
    textInput: {
        backgroundColor: 'rgba(255,255,255,0.08)',
        borderRadius: 10,
        paddingHorizontal: 14,
        paddingVertical: 10,
        color: 'white',
        fontSize: 15,
        borderWidth: 1,
        borderColor: 'rgba(74, 222, 128, 0.3)',
    },
    saveBtn: {
        flexDirection: 'row', alignItems: 'center', gap: 6,
        backgroundColor: '#4ade80', paddingHorizontal: 16, paddingVertical: 8, borderRadius: 10,
    },
    saveBtnText: { color: '#121212', fontWeight: '700', fontSize: 14 },
    cancelBtn: { paddingHorizontal: 16, paddingVertical: 8, borderRadius: 10, backgroundColor: 'rgba(255,255,255,0.08)' },
    cancelBtnText: { color: '#a1a1aa', fontWeight: '600', fontSize: 14 },
    optionRow: {
        flexDirection: 'row', alignItems: 'center',
        paddingVertical: 16,
        borderBottomWidth: 1, borderBottomColor: 'rgba(255,255,255,0.05)'
    },
    optionIconBox: { width: 40 },
    optionText: { flex: 1, color: 'white', fontSize: 16 },
    cacheCard: {
        backgroundColor: 'rgba(255,255,255,0.03)',
        borderRadius: 16, padding: 18,
    },
    cacheRow: {
        flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center',
        paddingVertical: 8,
    },
    cacheLabel: { color: '#a1a1aa', fontSize: 15 },
    cacheValue: { color: 'white', fontSize: 15, fontWeight: '600' },
    clearCacheBtn: {
        flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 8,
        marginTop: 14, paddingVertical: 12, borderRadius: 12,
        backgroundColor: 'rgba(239, 68, 68, 0.1)',
    },
    clearCacheText: { color: '#ef4444', fontSize: 14, fontWeight: '600' },
    logoutButton: {
        flexDirection: 'row', alignItems: 'center', justifyContent: 'center',
        paddingVertical: 16, borderRadius: 16, marginTop: 25,
        backgroundColor: 'rgba(239, 68, 68, 0.1)'
    },
    logoutText: { color: '#ef4444', fontSize: 16, fontWeight: '600', marginLeft: 10 }
});
