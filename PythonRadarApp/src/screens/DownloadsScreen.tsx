import React from 'react';
import { View, Text, StyleSheet, FlatList, TouchableOpacity } from 'react-native';
import { Feather } from '@expo/vector-icons';
import { useDownloads } from '../context/DownloadContext';
import { useNavigation } from '@react-navigation/native';

export default function DownloadsScreen() {
    const { userDownloads, setActiveMap } = useDownloads();
    const navigation = useNavigation<any>();

    return (
        <View style={styles.container}>
            <Text style={styles.headerTitle}>My Downloads</Text>
            <Text style={styles.headerSubtitle}>Your personal on-demand predictions • Tap to view on map</Text>

            {userDownloads.length === 0 ? (
                <View style={styles.emptyContainer}>
                    <Feather name="download-cloud" size={48} color="#3b82f6" style={{ marginBottom: 16 }} />
                    <Text style={styles.emptyTitle}>No Downloads Yet</Text>
                    <Text style={styles.emptyText}>Go to the Map, tap the layers button, and hit Download to save a personal copy of the current prediction.</Text>
                </View>
            ) : (
                <FlatList
                    data={userDownloads}
                    keyExtractor={item => item.id}
                    contentContainerStyle={{ paddingHorizontal: 20, paddingBottom: 20 }}
                    renderItem={({ item }) => (
                        <TouchableOpacity
                            style={styles.card}
                            onPress={() => {
                                setActiveMap(item.id, 'download');
                                navigation.navigate('Map');
                            }}
                        >
                            <View style={styles.iconBox}>
                                <Feather name="download" color="#3b82f6" size={24} />
                            </View>
                            <View style={styles.textContainer}>
                                <Text style={styles.cardTitle}>{item.title}</Text>
                                <Text style={styles.cardSubtitle}>{item.subtitle}</Text>
                            </View>
                            <Feather name="chevron-right" color="#a1a1aa" size={20} />
                        </TouchableOpacity>
                    )}
                />
            )}
        </View>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212', paddingTop: 60 },
    headerTitle: { color: 'white', fontSize: 22, fontWeight: 'bold', marginHorizontal: 20, marginBottom: 4 },
    headerSubtitle: { color: '#a1a1aa', fontSize: 12, marginHorizontal: 20, marginBottom: 20 },
    emptyContainer: {
        flex: 1, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 40,
    },
    emptyTitle: { color: 'white', fontSize: 18, fontWeight: 'bold', marginBottom: 8 },
    emptyText: { color: '#a1a1aa', fontSize: 14, textAlign: 'center', lineHeight: 22 },
    card: {
        flexDirection: 'row', alignItems: 'center',
        backgroundColor: 'rgba(255,255,255,0.03)',
        padding: 16, borderRadius: 16, marginBottom: 10,
        borderWidth: 1, borderColor: 'rgba(255,255,255,0.05)',
    },
    iconBox: {
        width: 48, height: 48, borderRadius: 14,
        backgroundColor: 'rgba(59, 130, 246, 0.1)',
        alignItems: 'center', justifyContent: 'center', marginRight: 14,
    },
    textContainer: { flex: 1 },
    cardTitle: { color: 'white', fontSize: 15, fontWeight: '600', marginBottom: 3 },
    cardSubtitle: { color: '#a1a1aa', fontSize: 13 },
});
