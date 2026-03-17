import React, { createContext, useState, useContext, useEffect, useCallback } from 'react';
import Constants from 'expo-constants';
import { useAuth } from './AuthContext';

const BACKEND_URL = Constants.expoConfig?.hostUri
    ? `http://${Constants.expoConfig.hostUri.split(':')[0]}:3000`
    : 'http://localhost:3000';

export type MapEntry = {
    id: string;
    title: string;
    subtitle: string;
    date: string;
    source: 'archive' | 'download';
    generatedAt?: string;
};

type DownloadContextType = {
    archiveMaps: MapEntry[];
    userDownloads: MapEntry[];
    activeMapId: string | null;
    activeMapSource: 'archive' | 'download' | 'live';
    setActiveMap: (id: string | null, source: 'archive' | 'download' | 'live') => void;
    clearActiveMap: () => void;
    refreshDownloads: () => void;
    downloadCurrent: () => Promise<boolean>;
};

const DownloadContext = createContext<DownloadContextType>({
    archiveMaps: [],
    userDownloads: [],
    activeMapId: null,
    activeMapSource: 'live',
    setActiveMap: () => { },
    clearActiveMap: () => { },
    refreshDownloads: () => { },
    downloadCurrent: async () => false,
});

export const DownloadProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
    const [archiveMaps, setArchiveMaps] = useState<MapEntry[]>([]);
    const [userDownloads, setUserDownloads] = useState<MapEntry[]>([]);
    const [activeMapId, setActiveMapId] = useState<string | null>(null);
    const [activeMapSource, setActiveMapSource] = useState<'archive' | 'download' | 'live'>('live');
    const { token } = useAuth();

    const setActiveMap = (id: string | null, source: 'archive' | 'download' | 'live') => {
        setActiveMapId(id);
        setActiveMapSource(source);
    };

    const clearActiveMap = () => {
        setActiveMapId(null);
        setActiveMapSource('live');
    };

    // Fetch official archives
    useEffect(() => {
        fetch(`${BACKEND_URL}/archives`)
            .then(res => res.json())
            .then(data => {
                if (Array.isArray(data)) setArchiveMaps(data);
            })
            .catch(err => console.error("Error fetching archives:", err));
    }, []);

    // Fetch user downloads
    const refreshDownloads = useCallback(() => {
        if (!token) {
            setUserDownloads([]);
            return;
        }
        fetch(`${BACKEND_URL}/downloads`, {
            headers: { 'Authorization': `Bearer ${token}` }
        })
            .then(res => res.json())
            .then(data => {
                if (Array.isArray(data)) setUserDownloads(data);
            })
            .catch(err => console.error("Error fetching downloads:", err));
    }, [token]);

    useEffect(() => { refreshDownloads(); }, [refreshDownloads]);

    // Save current prediction as a timestamped download
    const downloadCurrent = async (): Promise<boolean> => {
        if (!token) return false;
        try {
            const res = await fetch(`${BACKEND_URL}/download-current`, {
                method: 'POST',
                headers: { 'Authorization': `Bearer ${token}` }
            });
            const data = await res.json();
            if (data.success) {
                refreshDownloads(); // Refresh the list
                return true;
            }
            return false;
        } catch (err) {
            console.error("Error downloading:", err);
            return false;
        }
    };

    return (
        <DownloadContext.Provider value={{
            archiveMaps, userDownloads,
            activeMapId, activeMapSource,
            setActiveMap, clearActiveMap,
            refreshDownloads, downloadCurrent
        }}>
            {children}
        </DownloadContext.Provider>
    );
};

export const useDownloads = () => useContext(DownloadContext);
