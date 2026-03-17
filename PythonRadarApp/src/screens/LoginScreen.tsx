import React, { useState } from 'react';
import {
    View, Text, StyleSheet, TextInput, TouchableOpacity,
    KeyboardAvoidingView, Platform, Alert, ActivityIndicator
} from 'react-native';
import { Feather } from '@expo/vector-icons';
import { LinearGradient } from 'expo-linear-gradient';
import { useAuth } from '../context/AuthContext';

export default function LoginScreen({ navigation }: any) {
    const { login } = useAuth();
    const [email, setEmail] = useState('');
    const [password, setPassword] = useState('');
    const [showPassword, setShowPassword] = useState(false);
    const [loading, setLoading] = useState(false);

    const handleLogin = async () => {
        if (!email.trim()) return Alert.alert('Missing Email', 'Please enter your email address.');
        if (!password) return Alert.alert('Missing Password', 'Please enter your password.');

        setLoading(true);
        const success = await login(email, password);
        setLoading(false);

        if (!success) {
            Alert.alert('Login Failed', 'Invalid credentials. Password must be at least 4 characters.');
        }
    };

    return (
        <KeyboardAvoidingView style={styles.container} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
            <View style={styles.inner}>

                {/* Logo / Header */}
                <View style={styles.headerSection}>
                    <View style={styles.logoCircle}>
                        <Feather name="target" size={36} color="#4ade80" />
                    </View>
                    <Text style={styles.appName}>Python Radar</Text>
                    <Text style={styles.tagline}>Burmese Python Detection System</Text>
                </View>

                {/* Form */}
                <View style={styles.formSection}>
                    <Text style={styles.formTitle}>Welcome Back</Text>
                    <Text style={styles.formSubtitle}>Sign in to access your predictions</Text>

                    <View style={styles.inputContainer}>
                        <Feather name="mail" size={18} color="#a1a1aa" style={styles.inputIcon} />
                        <TextInput
                            style={styles.textInput}
                            placeholder="Email address"
                            placeholderTextColor="#555"
                            value={email}
                            onChangeText={setEmail}
                            keyboardType="email-address"
                            autoCapitalize="none"
                            autoCorrect={false}
                        />
                    </View>

                    <View style={styles.inputContainer}>
                        <Feather name="lock" size={18} color="#a1a1aa" style={styles.inputIcon} />
                        <TextInput
                            style={styles.textInput}
                            placeholder="Password"
                            placeholderTextColor="#555"
                            value={password}
                            onChangeText={setPassword}
                            secureTextEntry={!showPassword}
                        />
                        <TouchableOpacity onPress={() => setShowPassword(!showPassword)} style={styles.eyeButton}>
                            <Feather name={showPassword ? 'eye-off' : 'eye'} size={18} color="#a1a1aa" />
                        </TouchableOpacity>
                    </View>

                    <TouchableOpacity style={styles.forgotButton}>
                        <Text style={styles.forgotText}>Forgot Password?</Text>
                    </TouchableOpacity>

                    <TouchableOpacity style={styles.loginButton} onPress={handleLogin} disabled={loading}>
                        {loading ? (
                            <ActivityIndicator color="#121212" />
                        ) : (
                            <Text style={styles.loginButtonText}>Sign In</Text>
                        )}
                    </TouchableOpacity>
                </View>

                {/* Divider */}
                <View style={styles.dividerRow}>
                    <View style={styles.dividerLine} />
                    <Text style={styles.dividerText}>OR</Text>
                    <View style={styles.dividerLine} />
                </View>

                {/* Sign Up Link */}
                <View style={styles.bottomSection}>
                    <Text style={styles.noAccountText}>Don't have an account?</Text>
                    <TouchableOpacity onPress={() => navigation.navigate('Signup')}>
                        <Text style={styles.signUpLink}> Create Account</Text>
                    </TouchableOpacity>
                </View>
            </View>
        </KeyboardAvoidingView>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212' },
    inner: { flex: 1, justifyContent: 'center', paddingHorizontal: 30 },

    headerSection: { alignItems: 'center', marginBottom: 40 },
    logoCircle: {
        width: 80, height: 80, borderRadius: 40,
        backgroundColor: 'rgba(74, 222, 128, 0.1)',
        borderWidth: 2, borderColor: 'rgba(74, 222, 128, 0.3)',
        alignItems: 'center', justifyContent: 'center',
        marginBottom: 16,
    },
    appName: { color: 'white', fontSize: 28, fontWeight: 'bold', marginBottom: 4 },
    tagline: { color: '#a1a1aa', fontSize: 14 },

    formSection: { marginBottom: 24 },
    formTitle: { color: 'white', fontSize: 22, fontWeight: 'bold', marginBottom: 4 },
    formSubtitle: { color: '#a1a1aa', fontSize: 14, marginBottom: 24 },

    inputContainer: {
        flexDirection: 'row', alignItems: 'center',
        backgroundColor: 'rgba(255,255,255,0.06)',
        borderRadius: 14, borderWidth: 1, borderColor: 'rgba(255,255,255,0.08)',
        marginBottom: 14, paddingHorizontal: 14, height: 52,
    },
    inputIcon: { marginRight: 12 },
    textInput: { flex: 1, color: 'white', fontSize: 16 },
    eyeButton: { padding: 6 },

    forgotButton: { alignSelf: 'flex-end', marginBottom: 24 },
    forgotText: { color: '#4ade80', fontSize: 13, fontWeight: '600' },

    loginButton: {
        backgroundColor: '#4ade80', borderRadius: 14,
        height: 52, alignItems: 'center', justifyContent: 'center',
    },
    loginButtonText: { color: '#121212', fontSize: 17, fontWeight: 'bold' },

    dividerRow: { flexDirection: 'row', alignItems: 'center', marginVertical: 20 },
    dividerLine: { flex: 1, height: 1, backgroundColor: 'rgba(255,255,255,0.08)' },
    dividerText: { color: '#555', fontSize: 12, marginHorizontal: 16, fontWeight: '600' },

    bottomSection: { flexDirection: 'row', justifyContent: 'center' },
    noAccountText: { color: '#a1a1aa', fontSize: 14 },
    signUpLink: { color: '#4ade80', fontSize: 14, fontWeight: 'bold' },
});
