import React, { useState, useEffect } from 'react';
import { View, Text, StyleSheet, TouchableOpacity, Dimensions, ActivityIndicator, Alert, Image } from 'react-native';
import Mapbox from '@rnmapbox/maps';
import { BlurView } from 'expo-blur';
import { Feather } from '@expo/vector-icons';
import Constants from 'expo-constants';
import { useDownloads } from '../context/DownloadContext';
import { useAuth } from '../context/AuthContext';

const { width, height } = Dimensions.get('window');

// Dynamically resolve local computer IP for the backend API
const BACKEND_URL = Constants.expoConfig?.hostUri
    ? `http://${Constants.expoConfig.hostUri.split(':')[0]}:3000`
    : 'http://localhost:3000';

const MAPBOX_TOKEN = process.env.EXPO_PUBLIC_MAPBOX_TOKEN || 'YOUR_MAPBOX_PUBLIC_TOKEN_HERE';


import { useFocusEffect } from '@react-navigation/native';

export default function MapScreen() {
    const { activeMapId, activeMapSource, setActiveMap, clearActiveMap, downloadCurrent } = useDownloads();
    const { token } = useAuth();

    // Map States
    const [isSatellite, setIsSatellite] = useState(false);
    const [showPrediction, setShowPrediction] = useState(true);
    const [showPoints, setShowPoints] = useState(true);
    const [isNavigating, setIsNavigating] = useState(false);

    // Interactive Routing States
    const [userLocation, setUserLocation] = useState<number[] | null>(null);
    const [destination, setDestination] = useState<number[] | null>(null);
    const [routeGeoJSON, setRouteGeoJSON] = useState<any>(null);
    const [etaSeconds, setEtaSeconds] = useState<number>(0);
    const [distanceMeters, setDistanceMeters] = useState<number>(0);
    const [currentInstruction, setCurrentInstruction] = useState<string | null>(null);
    const SIMULATED_ORIGIN = [-80.2, 25.75]; // Miami / Edge of Everglades for field demo

    // UI States
    const [showOptions, setShowOptions] = useState(false);
    const [viewStaticMap, setViewStaticMap] = useState<string | null>(null);

    const [heatmapData, setHeatmapData] = useState<any>(null);
    const [isPredicting, setIsPredicting] = useState(false);

    const formatPredictionTime = (isoStr: string) => {
        const d = new Date(isoStr);
        return d.toLocaleDateString('en-US', {
            month: 'short', day: 'numeric', year: 'numeric',
            hour: 'numeric', minute: '2-digit',
            hour12: true, timeZone: 'America/New_York'
        });
    };

    // Automatically load the latest map, archive, or download
    React.useEffect(() => {
        setIsPredicting(true);
        let endpoint = '/latest';
        if (activeMapSource === 'archive' && activeMapId) {
            endpoint = `/archive/${activeMapId}`;
        } else if (activeMapSource === 'download' && activeMapId) {
            endpoint = `/download/${activeMapId}`;
        }
        const headers: any = {};
        if (token) headers['Authorization'] = `Bearer ${token}`;

        fetch(`${BACKEND_URL}${endpoint}`, { headers })
            .then(res => res.json())
            .then(data => {
                if (!data.error) setHeatmapData(data);
                setIsPredicting(false);
            })
            .catch(err => {
                console.log('Error hitting Map server:', err);
                setIsPredicting(false);
            });
    }, [activeMapId, activeMapSource]);

    const handlePredictNow = async () => {
        try {
            clearActiveMap(); // Switch back to live mode
            setIsPredicting(true);
            const res = await fetch(`${BACKEND_URL}/predict`, {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json',
                    ...(token ? { 'Authorization': `Bearer ${token}` } : {})
                },
                body: JSON.stringify({}) // Uses today's date by default backend logic
            });
            const data = await res.json();

            if (data.error) {
                Alert.alert('Prediction Failed', data.error);
            } else {
                setHeatmapData(data);
                setShowPrediction(true);
            }
        } catch (err: any) {
            Alert.alert('Network Error', 'Could not reach the Prediction Engine.');
        } finally {
            setIsPredicting(false);
        }
    };

    const handleMapPress = async (e: any) => {
        if (!isNavigating) return;

        const coords = e.geometry.coordinates; // [lon, lat]
        const origin = userLocation || SIMULATED_ORIGIN;
        setDestination(coords);

        try {
            const url = `https://api.mapbox.com/directions/v5/mapbox/driving/${origin[0]},${origin[1]};${coords[0]},${coords[1]}?geometries=geojson&steps=true&access_token=${MAPBOX_TOKEN}`;
            const res = await fetch(url);
            const json = await res.json();

            if (json.routes && json.routes.length > 0) {
                const route = json.routes[0];
                setRouteGeoJSON(route.geometry);
                setEtaSeconds(route.duration);
                setDistanceMeters(route.distance);

                // Extract the first meaningful turn guidance instruction
                if (route.legs && route.legs[0] && route.legs[0].steps && route.legs[0].steps.length > 0) {
                    // Usually step 0 is "Drive north", step 1 is the first turn.
                    const firstStep = route.legs[0].steps.length > 1 ? route.legs[0].steps[1] : route.legs[0].steps[0];
                    setCurrentInstruction(firstStep.maneuver.instruction);
                } else {
                    setCurrentInstruction("Proceed to the highlighted route.");
                }

            } else {
                setDestination(null);
                Alert.alert("No Road Found", "Mapbox cannot generate a driving route to this deep swamp area. Please tap closer to a valid road.");
            }
        } catch (err) {
            setDestination(null);
            console.error("Routing error:", err);
            Alert.alert("Routing Failed", "Unable to contact Mapbox Directions API.");
        }
    };

    return (
        <View style={styles.container}>
            <Mapbox.MapView
                style={styles.map}
                styleURL={isSatellite ? Mapbox.StyleURL.Satellite : Mapbox.StyleURL.Dark}
                logoEnabled={false}
                attributionEnabled={false}
                scaleBarEnabled={false}
                onPress={handleMapPress}
            >
                <Mapbox.Camera
                    zoomLevel={9}
                    centerCoordinate={[-80.5, 26.0]}
                    animationMode="flyTo"
                    animationDuration={2000}
                    followUserLocation={isNavigating}
                    followUserMode={Mapbox.UserTrackingMode.FollowWithCourse}
                    followZoomLevel={isNavigating ? 16 : undefined}
                    followPitch={isNavigating ? 60 : 0}
                />

                {/* Device Hardware GPS Tracker */}
                <Mapbox.UserLocation
                    visible={true}
                    onUpdate={(location) => {
                        if (location && location.coords) {
                            setUserLocation([location.coords.longitude, location.coords.latitude]);
                        }
                    }}
                />

                {/* Python Probability Heatmap Vector Overlay */}
                {showPrediction && heatmapData?.geojson && (
                    <Mapbox.ShapeSource id="heatmapSource" shape={heatmapData.geojson}>
                        <Mapbox.FillLayer
                            id="heatmapFill"
                            style={{
                                fillColor: [
                                    'match',
                                    ['to-number', ['get', 'class_id']],
                                    2, 'rgba(0, 114, 178, 0.6)',  // 30-40% : Blue
                                    3, 'rgba(240, 228, 66, 0.6)', // 40-50% : Yellow
                                    4, 'rgba(213, 94, 0, 0.7)',   // 50-60% : Orange
                                    5, 'rgba(204, 0, 0, 0.8)',    // 60%+   : Red
                                    'rgba(0, 0, 0, 0)'            // Fallback (Hide noise)
                                ],
                                fillOutlineColor: 'rgba(0, 0, 0, 0.0)'
                            }}
                        />
                    </Mapbox.ShapeSource>
                )}

                {/* Historical Python Capture Points (Filtered to >30% Favorable Zones) */}
                {showPoints && heatmapData?.historicalGeojson && (
                    <Mapbox.ShapeSource id="historicalSource" shape={heatmapData.historicalGeojson}>
                        <Mapbox.CircleLayer
                            id="historicalCircles"
                            style={{
                                circleRadius: 3.5,
                                circleColor: '#ef4444',
                                circleStrokeColor: '#ffffff',
                                circleStrokeWidth: 1.5,
                            }}
                        />
                    </Mapbox.ShapeSource>
                )}

                {/* Simulated Navigation Route Line & Markers */}
                {isNavigating && routeGeoJSON && (
                    <Mapbox.ShapeSource id="routeSource" shape={{
                        type: 'FeatureCollection',
                        features: [{
                            type: 'Feature',
                            properties: {},
                            geometry: routeGeoJSON
                        }]
                    }}>
                        <Mapbox.LineLayer
                            id="routeLine"
                            style={{
                                lineColor: '#3b82f6',
                                lineWidth: 6,
                                lineCap: 'round',
                                lineJoin: 'round'
                            }}
                        />
                    </Mapbox.ShapeSource>
                )}

                {isNavigating && destination && (
                    <Mapbox.PointAnnotation id="destMarker" coordinate={destination}>
                        <View style={[styles.pythonMarker, { backgroundColor: '#3b82f6' }]} />
                    </Mapbox.PointAnnotation>
                )}
                {isNavigating && !userLocation && (
                    <Mapbox.PointAnnotation id="originMarker" coordinate={SIMULATED_ORIGIN}>
                        <View style={[styles.pythonMarker, { backgroundColor: '#4ade80' }]} />
                    </Mapbox.PointAnnotation>
                )}
            </Mapbox.MapView>

            {/* Top Status Bar (Everglades FL / Live Prediction) */}
            <View pointerEvents="box-none" style={styles.topContainer}>
                <BlurView intensity={80} tint="dark" style={styles.topBar}>
                    <View style={styles.topBarContent}>
                        <View style={styles.titleContainer}>
                            <Text style={styles.titleText}>{activeMapSource !== 'live' ? (activeMapSource === 'archive' ? 'OFFICIAL ARCHIVE' : 'PERSONAL DOWNLOAD') : 'EVERGLADES, FL'}</Text>
                            <View style={styles.liveIndicatorRow}>
                                <View style={[styles.greenDot, activeMapSource === 'archive' ? { backgroundColor: '#facc15' } : activeMapSource === 'download' ? { backgroundColor: '#3b82f6' } : {}]} />
                                <Text style={styles.subtitleText}>
                                    {activeMapSource === 'archive' ? `Archive: ${activeMapId}` : activeMapSource === 'download' ? 'Custom Download' : 'Live Prediction'}
                                </Text>
                            </View>
                            <Text style={{ color: '#a1a1aa', fontSize: 11, marginTop: 3 }}>
                                {heatmapData?.generatedAt
                                    ? `Predicted: ${formatPredictionTime(heatmapData.generatedAt)}`
                                    : 'Loading prediction...'}
                            </Text>
                        </View>
                        <TouchableOpacity
                            style={[styles.actionButton, showOptions && styles.actionButtonActive]}
                            onPress={() => setShowOptions(!showOptions)}
                        >
                            <Feather name={showOptions ? "x" : "layers"} color="white" size={24} />
                        </TouchableOpacity>
                    </View>
                </BlurView>

                {/* Map Options Floating Menu */}
                {showOptions && (
                    <BlurView intensity={90} tint="dark" style={styles.optionsMenu}>
                        <Text style={styles.menuHeader}>Map Settings</Text>

                        <Text style={styles.sectionTitle}>Base Map</Text>
                        <View style={styles.toggleRow}>
                            <TouchableOpacity style={[styles.optionBtn, !isSatellite && styles.optionBtnActive]} onPress={() => setIsSatellite(false)}>
                                <Feather name="map" color={!isSatellite ? "#4ade80" : "#a1a1aa"} size={20} />
                                <Text style={[styles.optionTxt, !isSatellite && styles.optionTxtActive]}>Dark Standard</Text>
                            </TouchableOpacity>
                            <TouchableOpacity style={[styles.optionBtn, isSatellite && styles.optionBtnActive]} onPress={() => setIsSatellite(true)}>
                                <Feather name="map" color={isSatellite ? "#4ade80" : "#a1a1aa"} size={20} />
                                <Text style={[styles.optionTxt, isSatellite && styles.optionTxtActive]}>Satellite</Text>
                            </TouchableOpacity>
                        </View>

                        <Text style={styles.sectionTitle}>Overlays</Text>
                        <View style={styles.toggleRow}>
                            <TouchableOpacity style={[styles.optionBtn, showPrediction && styles.optionBtnActive]} onPress={() => setShowPrediction(!showPrediction)}>
                                <Feather name="layers" color={showPrediction ? "#4ade80" : "#a1a1aa"} size={20} />
                                <Text style={[styles.optionTxt, showPrediction && styles.optionTxtActive]}>Prediction</Text>
                            </TouchableOpacity>
                            <TouchableOpacity style={[styles.optionBtn, showPoints && styles.optionBtnActive]} onPress={() => setShowPoints(!showPoints)}>
                                <Feather name="map-pin" color={showPoints ? "#4ade80" : "#a1a1aa"} size={20} />
                                <Text style={[styles.optionTxt, showPoints && styles.optionTxtActive]}>Hist Points</Text>
                            </TouchableOpacity>
                        </View>

                        <Text style={styles.sectionTitle}>Validation Dashboard</Text>
                        <View style={styles.toggleRow}>
                            <TouchableOpacity style={styles.optionBtn} onPress={() => { setViewStaticMap('prediction'); setShowOptions(false); }}>
                                <Feather name="image" color="#a1a1aa" size={20} />
                                <Text style={styles.optionTxt}>Raw Prediction</Text>
                            </TouchableOpacity>
                            {heatmapData?.historicalUrl && (
                                <TouchableOpacity style={styles.optionBtn} onPress={() => { setViewStaticMap('historical'); setShowOptions(false); }}>
                                    <Feather name="clock" color="#a1a1aa" size={20} />
                                    <Text style={styles.optionTxt}>Historical Val</Text>
                                </TouchableOpacity>
                            )}
                        </View>

                        <Text style={styles.sectionTitle}>Tools</Text>
                        <View style={styles.toggleRow}>
                            <TouchableOpacity style={[styles.optionBtn, isNavigating && styles.optionBtnActive]} onPress={() => setIsNavigating(!isNavigating)}>
                                <Feather name="navigation" color={isNavigating ? "#4ade80" : "#a1a1aa"} size={20} />
                                <Text style={[styles.optionTxt, isNavigating && styles.optionTxtActive]}>Turn-by-Turn</Text>
                            </TouchableOpacity>
                            <TouchableOpacity style={styles.optionBtn} onPress={async () => {
                                setShowOptions(false);
                                const success = await downloadCurrent();
                                if (success) {
                                    Alert.alert(
                                        'Downloaded!',
                                        'Prediction saved to your personal downloads with a unique timestamp. It will never overwrite previous downloads.',
                                        [{
                                            text: 'View Downloads', onPress: () => {
                                                // Navigation handled by user tapping Downloads tab
                                            }
                                        }, { text: 'OK' }]
                                    );
                                } else {
                                    Alert.alert('Download Failed', 'No current prediction files found. Try running Predict Now first.');
                                }
                            }}>
                                <Feather name="download" color="#3b82f6" size={20} />
                                <Text style={[styles.optionTxt, { color: '#3b82f6' }]}>Download</Text>
                            </TouchableOpacity>
                        </View>
                    </BlurView>
                )}
            </View>

            {/* Giant Predict Now Action Button */}
            {!isNavigating && (
                <View style={styles.predictContainer}>
                    <TouchableOpacity
                        style={[styles.predictButton, isPredicting && { backgroundColor: '#3b82f6', opacity: 0.9 }]}
                        onPress={handlePredictNow}
                        disabled={isPredicting}
                    >
                        {isPredicting ? (
                            <ActivityIndicator color="white" size="small" />
                        ) : (
                            <Feather name="zap" color="white" size={24} />
                        )}
                        <Text style={[styles.predictText, isPredicting && { color: 'white' }]}>
                            {isPredicting ? "ANALYZING TENSORS..." : "PREDICT NOW"}
                        </Text>
                        {!isPredicting && (
                            <View style={styles.predictBadge}>
                                <Text style={styles.predictBadgeText}>Live R Model</Text>
                            </View>
                        )}
                    </TouchableOpacity>
                </View>
            )}

            {/* Bottom Floating Card (Navigation / Status) - Only visible when routing */}
            {isNavigating && (
                <BlurView intensity={80} tint="dark" style={styles.bottomCard}>
                    <View style={styles.routeHeader}>
                        <Feather name="navigation" color="#4ade80" size={28} style={{ transform: [{ rotate: '45deg' }] }} />
                        <View style={styles.routeTextContainer}>
                            <Text style={styles.routeInstructions}>
                                {destination ? (currentInstruction || 'Follow directions closely.') : 'Tap anywhere on the map'}
                            </Text>
                            <Text style={[styles.routeInstructions, { fontSize: 14, color: '#a1a1aa', marginTop: 4 }]}>
                                {destination ? 'Drive safely towards the hunting zone.' : 'to set routing destination.'}
                            </Text>
                        </View>
                    </View>

                    <View style={styles.routeFooter}>
                        <Text style={styles.etaText}>
                            {etaSeconds > 0 ? `ETA ${Math.ceil(etaSeconds / 60)} min • ${(distanceMeters * 0.000621371).toFixed(1)} mi` : "Calculating Route..."}
                        </Text>
                        <TouchableOpacity style={styles.endRouteButton} onPress={() => {
                            setIsNavigating(false);
                            setRouteGeoJSON(null);
                            setDestination(null);
                            setEtaSeconds(0);
                            setDistanceMeters(0);
                            setCurrentInstruction(null);
                        }}>
                            <Text style={styles.endRouteText}>End Route</Text>
                        </TouchableOpacity>
                    </View>
                </BlurView>
            )}

            {/* Full Screen Image Viewer Modal for Classic R Dashboard Output */}
            {viewStaticMap && heatmapData && (
                <View style={[StyleSheet.absoluteFillObject, { zIndex: 100 }]}>
                    <BlurView intensity={100} tint="dark" style={StyleSheet.absoluteFillObject} />
                    <View style={{ flex: 1, justifyContent: 'center', alignItems: 'center', padding: 20 }}>
                        <TouchableOpacity style={{ position: 'absolute', top: 50, right: 20, zIndex: 110 }} onPress={() => setViewStaticMap(null)}>
                            <Feather name="x-circle" size={40} color="white" />
                        </TouchableOpacity>
                        <Image
                            source={{ uri: `${BACKEND_URL}${viewStaticMap === 'prediction' ? heatmapData.predictionUrl : heatmapData.historicalUrl}` }}
                            style={{ width: '100%', height: '80%', resizeMode: 'contain' }}
                        />
                    </View>
                </View>
            )}
        </View>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212' },
    map: { flex: 1, width: '100%', height: '100%' },
    pythonMarker: { width: 14, height: 14, backgroundColor: '#ef4444', borderRadius: 7, borderColor: 'white', borderWidth: 2 },
    topContainer: {
        position: 'absolute',
        top: 50,
        left: 20,
        right: 20,
        zIndex: 10,
    },
    topBar: {
        borderRadius: 24,
        overflow: 'hidden',
    },
    topBarContent: {
        flexDirection: 'row',
        alignItems: 'center',
        justifyContent: 'space-between',
        paddingHorizontal: 20,
        paddingVertical: 15,
        backgroundColor: 'rgba(26, 27, 30, 0.4)',
    },
    titleContainer: { flex: 1 },
    titleText: { color: '#a1a1aa', fontSize: 13, fontWeight: '600', letterSpacing: 1 },
    liveIndicatorRow: { flexDirection: 'row', alignItems: 'center', marginTop: 4 },
    greenDot: { width: 8, height: 8, borderRadius: 4, backgroundColor: '#4ade80', marginRight: 6 },
    subtitleText: { color: '#ffffff', fontSize: 16, fontWeight: 'bold' },
    actionButton: {
        width: 48,
        height: 48,
        borderRadius: 24,
        backgroundColor: 'rgba(255,255,255,0.1)',
        alignItems: 'center',
        justifyContent: 'center',
    },
    actionButtonActive: {
        backgroundColor: '#3b82f6',
    },
    optionsMenu: {
        marginTop: 15,
        borderRadius: 24,
        padding: 20,
        overflow: 'hidden',
        backgroundColor: 'rgba(26, 27, 30, 0.85)',
    },
    menuHeader: { color: 'white', fontSize: 20, fontWeight: 'bold', marginBottom: 15 },
    sectionTitle: { color: '#a1a1aa', fontSize: 12, fontWeight: '600', textTransform: 'uppercase', marginBottom: 10, marginTop: 15 },
    toggleRow: { flexDirection: 'row', justifyContent: 'space-between' },
    optionBtn: {
        flexDirection: 'row', alignItems: 'center', justifyContent: 'center',
        backgroundColor: 'rgba(255,255,255,0.05)',
        paddingVertical: 12, borderRadius: 12,
        flex: 0.48,
        borderWidth: 1, borderColor: 'rgba(255,255,255,0.02)'
    },
    optionBtnActive: {
        backgroundColor: 'rgba(74, 222, 128, 0.1)',
        borderColor: 'rgba(74, 222, 128, 0.3)'
    },
    optionTxt: { color: '#a1a1aa', fontSize: 14, fontWeight: '500', marginLeft: 8 },
    optionTxtActive: { color: '#4ade80' },
    bottomCard: {
        position: 'absolute',
        bottom: 20,
        left: 20,
        right: 20,
        borderRadius: 24,
        padding: 20,
        overflow: 'hidden',
        backgroundColor: 'rgba(26, 27, 30, 0.95)',
    },
    routeHeader: { flexDirection: 'row', alignItems: 'center', marginBottom: 20 },
    routeTextContainer: { marginLeft: 15 },
    routeInstructions: { color: '#ffffff', fontSize: 18, fontWeight: '600' },
    routeFooter: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center' },
    etaText: { color: '#a1a1aa', fontSize: 16, fontWeight: '500' },
    endRouteButton: { backgroundColor: 'rgba(255,255,255,0.1)', paddingVertical: 10, paddingHorizontal: 20, borderRadius: 20 },
    endRouteText: { color: '#ef4444', fontWeight: 'bold' },
    predictContainer: {
        position: 'absolute',
        bottom: 25,
        left: 20,
        right: 20,
        zIndex: 20,
        alignItems: 'center',
    },
    predictButton: {
        flexDirection: 'row',
        alignItems: 'center',
        justifyContent: 'center',
        backgroundColor: '#4ade80',
        paddingVertical: 18,
        paddingHorizontal: 25,
        borderRadius: 30,
        width: '100%',
        shadowColor: '#4ade80',
        shadowOffset: { width: 0, height: 8 },
        shadowOpacity: 0.4,
        shadowRadius: 15,
        elevation: 10,
    },
    predictText: {
        color: '#121212',
        fontSize: 18,
        fontWeight: '900',
        letterSpacing: 2,
        marginLeft: 12,
        marginRight: 10,
    },
    predictBadge: {
        backgroundColor: 'rgba(0,0,0,0.2)',
        paddingHorizontal: 10,
        paddingVertical: 4,
        borderRadius: 12,
    },
    predictBadgeText: {
        color: '#121212',
        fontSize: 10,
        fontWeight: 'bold',
        textTransform: 'uppercase',
    }
});
