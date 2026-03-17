import React, { useState } from 'react';
import {
    View, Text, StyleSheet, TextInput, TouchableOpacity,
    KeyboardAvoidingView, Platform, Alert, ActivityIndicator, ScrollView
} from 'react-native';
import { Feather } from '@expo/vector-icons';
import { useAuth } from '../context/AuthContext';

export default function SignupScreen({ navigation }: any) {
    const { signup } = useAuth();
    const [name, setName] = useState('');
    const [email, setEmail] = useState('');
    const [password, setPassword] = useState('');
    const [confirmPassword, setConfirmPassword] = useState('');
    const [showPassword, setShowPassword] = useState(false);
    const [loading, setLoading] = useState(false);
    const [agreedToTerms, setAgreedToTerms] = useState(false);

    const handleSignup = async () => {
        if (!name.trim()) return Alert.alert('Missing Name', 'Please enter your full name.');
        if (!email.trim()) return Alert.alert('Missing Email', 'Please enter your email address.');
        if (password.length < 6) return Alert.alert('Weak Password', 'Password must be at least 6 characters.');
        if (password !== confirmPassword) return Alert.alert('Password Mismatch', 'Passwords do not match.');
        if (!agreedToTerms) return Alert.alert('Terms Required', 'Please accept the terms and conditions.');

        setLoading(true);
        const success = await signup(name, email, password);
        setLoading(false);

        if (!success) {
            Alert.alert('Signup Failed', 'Please check your information and try again.');
        }
    };

    const passwordStrength = () => {
        if (password.length === 0) return { label: '', color: '#555', width: 0 };
        if (password.length < 6) return { label: 'Weak', color: '#ef4444', width: 33 };
        if (password.length < 10) return { label: 'Good', color: '#facc15', width: 66 };
        return { label: 'Strong', color: '#4ade80', width: 100 };
    };

    const strength = passwordStrength();

    return (
        <KeyboardAvoidingView style={styles.container} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
            <ScrollView contentContainerStyle={styles.inner} keyboardShouldPersistTaps="handled">

                {/* Back Button */}
                <TouchableOpacity style={styles.backButton} onPress={() => navigation.goBack()}>
                    <Feather name="arrow-left" size={22} color="#a1a1aa" />
                </TouchableOpacity>

                {/* Header */}
                <View style={styles.headerSection}>
                    <View style={styles.logoCircle}>
                        <Feather name="user-plus" size={32} color="#4ade80" />
                    </View>
                    <Text style={styles.formTitle}>Create Account</Text>
                    <Text style={styles.formSubtitle}>Join the Python Radar research network</Text>
                </View>

                {/* Form */}
                <View style={styles.formSection}>
                    <View style={styles.inputContainer}>
                        <Feather name="user" size={18} color="#a1a1aa" style={styles.inputIcon} />
                        <TextInput
                            style={styles.textInput}
                            placeholder="Full Name"
                            placeholderTextColor="#555"
                            value={name}
                            onChangeText={setName}
                            autoCapitalize="words"
                        />
                    </View>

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
                            placeholder="Password (min 6 chars)"
                            placeholderTextColor="#555"
                            value={password}
                            onChangeText={setPassword}
                            secureTextEntry={!showPassword}
                        />
                        <TouchableOpacity onPress={() => setShowPassword(!showPassword)} style={styles.eyeButton}>
                            <Feather name={showPassword ? 'eye-off' : 'eye'} size={18} color="#a1a1aa" />
                        </TouchableOpacity>
                    </View>

                    {/* Password Strength Indicator */}
                    {password.length > 0 && (
                        <View style={styles.strengthRow}>
                            <View style={styles.strengthBarBg}>
                                <View style={[styles.strengthBarFill, { width: `${strength.width}%`, backgroundColor: strength.color }]} />
                            </View>
                            <Text style={[styles.strengthLabel, { color: strength.color }]}>{strength.label}</Text>
                        </View>
                    )}

                    <View style={styles.inputContainer}>
                        <Feather name="check-circle" size={18} color="#a1a1aa" style={styles.inputIcon} />
                        <TextInput
                            style={styles.textInput}
                            placeholder="Confirm Password"
                            placeholderTextColor="#555"
                            value={confirmPassword}
                            onChangeText={setConfirmPassword}
                            secureTextEntry={!showPassword}
                        />
                        {confirmPassword.length > 0 && password === confirmPassword && (
                            <Feather name="check" size={18} color="#4ade80" />
                        )}
                    </View>

                    {/* Terms */}
                    <TouchableOpacity style={styles.termsRow} onPress={() => setAgreedToTerms(!agreedToTerms)}>
                        <View style={[styles.checkbox, agreedToTerms && styles.checkboxChecked]}>
                            {agreedToTerms && <Feather name="check" size={14} color="#121212" />}
                        </View>
                        <Text style={styles.termsText}>I agree to the <Text style={styles.termsLink}>Terms of Service</Text> and <Text style={styles.termsLink}>Privacy Policy</Text></Text>
                    </TouchableOpacity>

                    <TouchableOpacity
                        style={[styles.signupButton, (!agreedToTerms) && styles.signupButtonDisabled]}
                        onPress={handleSignup}
                        disabled={loading}
                    >
                        {loading ? (
                            <ActivityIndicator color="#121212" />
                        ) : (
                            <Text style={styles.signupButtonText}>Create Account</Text>
                        )}
                    </TouchableOpacity>
                </View>

                {/* Sign In Link */}
                <View style={styles.bottomSection}>
                    <Text style={styles.hasAccountText}>Already have an account?</Text>
                    <TouchableOpacity onPress={() => navigation.goBack()}>
                        <Text style={styles.signInLink}> Sign In</Text>
                    </TouchableOpacity>
                </View>
            </ScrollView>
        </KeyboardAvoidingView>
    );
}

const styles = StyleSheet.create({
    container: { flex: 1, backgroundColor: '#121212' },
    inner: { flexGrow: 1, justifyContent: 'center', paddingHorizontal: 30, paddingVertical: 40 },

    backButton: {
        position: 'absolute', top: 60, left: 0,
        width: 44, height: 44, borderRadius: 22,
        backgroundColor: 'rgba(255,255,255,0.06)',
        alignItems: 'center', justifyContent: 'center',
    },

    headerSection: { alignItems: 'center', marginBottom: 32 },
    logoCircle: {
        width: 72, height: 72, borderRadius: 36,
        backgroundColor: 'rgba(74, 222, 128, 0.1)',
        borderWidth: 2, borderColor: 'rgba(74, 222, 128, 0.3)',
        alignItems: 'center', justifyContent: 'center',
        marginBottom: 16,
    },
    formTitle: { color: 'white', fontSize: 24, fontWeight: 'bold', marginBottom: 4 },
    formSubtitle: { color: '#a1a1aa', fontSize: 14 },

    formSection: { marginBottom: 20 },

    inputContainer: {
        flexDirection: 'row', alignItems: 'center',
        backgroundColor: 'rgba(255,255,255,0.06)',
        borderRadius: 14, borderWidth: 1, borderColor: 'rgba(255,255,255,0.08)',
        marginBottom: 14, paddingHorizontal: 14, height: 52,
    },
    inputIcon: { marginRight: 12 },
    textInput: { flex: 1, color: 'white', fontSize: 16 },
    eyeButton: { padding: 6 },

    strengthRow: { flexDirection: 'row', alignItems: 'center', marginBottom: 14, marginTop: -6 },
    strengthBarBg: { flex: 1, height: 4, borderRadius: 2, backgroundColor: 'rgba(255,255,255,0.08)', marginRight: 10 },
    strengthBarFill: { height: 4, borderRadius: 2 },
    strengthLabel: { fontSize: 11, fontWeight: '700', width: 45 },

    termsRow: { flexDirection: 'row', alignItems: 'center', marginBottom: 20, marginTop: 4 },
    checkbox: {
        width: 22, height: 22, borderRadius: 6,
        borderWidth: 2, borderColor: 'rgba(255,255,255,0.15)',
        alignItems: 'center', justifyContent: 'center', marginRight: 10,
    },
    checkboxChecked: { backgroundColor: '#4ade80', borderColor: '#4ade80' },
    termsText: { flex: 1, color: '#a1a1aa', fontSize: 13, lineHeight: 18 },
    termsLink: { color: '#4ade80', fontWeight: '600' },

    signupButton: {
        backgroundColor: '#4ade80', borderRadius: 14,
        height: 52, alignItems: 'center', justifyContent: 'center',
    },
    signupButtonDisabled: { opacity: 0.5 },
    signupButtonText: { color: '#121212', fontSize: 17, fontWeight: 'bold' },

    bottomSection: { flexDirection: 'row', justifyContent: 'center', marginTop: 10 },
    hasAccountText: { color: '#a1a1aa', fontSize: 14 },
    signInLink: { color: '#4ade80', fontSize: 14, fontWeight: 'bold' },
});
