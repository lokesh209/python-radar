import React, { useState } from 'react';
import { View, Text, StyleSheet, ScrollView, TouchableOpacity } from 'react-native';
import { LinearGradient } from 'expo-linear-gradient';
import { useDownloads } from '../context/DownloadContext';
import { Feather } from '@expo/vector-icons';
import { useNavigation } from '@react-navigation/native';

export default function ArchiveScreen() {
    const { archiveMaps, setActiveMap } = useDownloads();
    const [activeIndex, setActiveIndex] = useState(0);
    const navigation = useNavigation<any>();

    return (
        <View style={styles.container}>
            <Text style={styles.headerTitle}>Official Daily Forecasts</Text>
            <Text style={styles.headerSubtitle}>Auto-generated at 6:00 PM daily • Same for all users</Text>

            <View style={styles.dateSelector}>
                <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.scrollContent}>
                    {archiveMaps.length > 0 ? archiveMaps.map((item, index) => {
                        const parts = item.date.split('-');
                        const dayTxt = parts.length === 3 ? parts[2] : item.date.substring(0, 2);
                        const monthTxt = parts.length === 3 ? ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][parseInt(parts[1]) - 1] : '';
                        const active = index === activeIndex;
                        return (
                            <TouchableOpacity
                                key={index}
                                style={[styles.dateCard, active && styles.dateCardActive]}
                                onPress={() => setActiveIndex(index)}
                            >
                                <Text style={[styles.dayText, active && styles.dayTextActive]}>{monthTxt}</Text>
                                <Text style={[styles.dateText, active && styles.dateTextActive]}>{dayTxt}</Text>
                            </TouchableOpacity>
                        );
                    }) : (
                        <Text style={{ color: '#a1a1aa', marginTop: 30 }}>No archived forecasts found.</Text>
                    )}
                </ScrollView>
            </View>

            <View style={styles.content}>
                {archiveMaps.length > 0 && archiveMaps[activeIndex] ? (
                    <LinearGradient colors={['rgba(255,255,255,0.05)', 'rgba(255,255,255,0.0)']} style={[styles.placeholderCard, { alignItems: 'center' }]}>
                        <Feather name="archive" size={32} color="#4ade80" style={{ marginBottom: 15 }} />
                        <Text style={{ color: 'white', fontSize: 18, fontWeight: 'bold', marginBottom: 5 }}>{archiveMaps[activeIndex].title}</Text>
                        <Text style={{ color: '#a1a1aa', fontSize: 14, marginBottom: 5 }}>{archiveMaps[activeIndex].subtitle}</Text>
                        <Text style={{ color: '#a1a1aa', fontSize: 12, marginBottom: 20, fontStyle: 'italic' }}>Official forecast • Shared across all users</Text>

                        <TouchableOpacity
                            style={{ backgroundColor: '#4ade80', paddingHorizontal: 20, paddingVertical: 10, borderRadius: 10 }}
                            onPress={() => {
                                const selectedMap = archiveMaps[activeIndex];
                                if (selectedMap) {
                                    setActiveMap(selectedMap.date, 'archive');
                                    navigation.navigate('Map');
                                }
                            }}
                        >
                            <Text style={{ color: '#1a1b1e', fontWeight: 'bold' }}>Load Archive to Map</Text>
                        </TouchableOpacity>
                    </LinearGradient>
                ) : (
                    <LinearGradient colors={['rgba(255,255,255,0.05)', 'rgba(255,255,255,0.0)']} style={styles.placeholderCard}>
                        <Text style={styles.placeholderText}>Select a prior date to load the official daily forecast onto the map.</Text>
                    </LinearGradient>
                )}
            </View>
        </View>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212', paddingTop: 60 },
    headerTitle: { color: 'white', fontSize: 22, fontWeight: 'bold', marginHorizontal: 20, marginBottom: 4 },
    headerSubtitle: { color: '#a1a1aa', fontSize: 12, marginHorizontal: 20, marginBottom: 20 },
    dateSelector: { height: 100 },
    scrollContent: { paddingHorizontal: 15 },
    dateCard: {
        width: 70, height: 80,
        backgroundColor: 'rgba(255,255,255,0.05)',
        borderRadius: 16,
        marginHorizontal: 5,
        alignItems: 'center',
        justifyContent: 'center',
        borderWidth: 1,
        borderColor: 'rgba(255,255,255,0.1)'
    },
    dateCardActive: { backgroundColor: '#ffffff', borderColor: '#ffffff' },
    dayText: { color: '#a1a1aa', fontSize: 13, fontWeight: '600', marginBottom: 4 },
    dayTextActive: { color: '#1a1b1e' },
    dateText: { color: '#ffffff', fontSize: 22, fontWeight: 'bold' },
    dateTextActive: { color: '#1a1b1e' },
    content: { flex: 1, padding: 20 },
    placeholderCard: { padding: 20, borderRadius: 20, borderWidth: 1, borderColor: 'rgba(255,255,255,0.1)' },
    placeholderText: { color: '#a1a1aa', fontSize: 16, lineHeight: 24, textAlign: 'center' }
});
