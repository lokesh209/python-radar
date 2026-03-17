import React, { createContext, useState, useContext, useEffect } from 'react';
import Constants from 'expo-constants';

const BACKEND_URL = Constants.expoConfig?.hostUri
    ? `http://${Constants.expoConfig.hostUri.split(':')[0]}:3000`
    : 'http://localhost:3000';

type AuthContextType = {
    isAuthenticated: boolean;
    user: { id?: number; name: string; email: string } | null;
    token: string | null;
    login: (email: string, password: string) => Promise<boolean>;
    signup: (name: string, email: string, password: string) => Promise<boolean>;
    logout: () => void;
};

const AuthContext = createContext<AuthContextType>({
    isAuthenticated: false,
    user: null,
    token: null,
    login: async () => false,
    signup: async () => false,
    logout: () => { },
});

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
    const [isAuthenticated, setIsAuthenticated] = useState(false);
    const [user, setUser] = useState<{ id?: number; name: string; email: string } | null>(null);
    const [token, setToken] = useState<string | null>(null);

    const login = async (email: string, password: string): Promise<boolean> => {
        try {
            const response = await fetch(`${BACKEND_URL}/auth/login`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ email: email.trim().toLowerCase(), password }),
            });
            const data = await response.json();
            if (data.success) {
                setToken(data.token);
                setUser(data.user);
                setIsAuthenticated(true);
                return true;
            }
            return false;
        } catch (e) {
            console.error('Login error:', e);
            return false;
        }
    };

    const signup = async (name: string, email: string, password: string): Promise<boolean> => {
        try {
            const response = await fetch(`${BACKEND_URL}/auth/signup`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ name: name.trim(), email: email.trim().toLowerCase(), password }),
            });
            const data = await response.json();
            if (data.success) {
                setToken(data.token);
                setUser(data.user);
                setIsAuthenticated(true);
                return true;
            }
            return false;
        } catch (e) {
            console.error('Signup error:', e);
            return false;
        }
    };

    const logout = () => {
        setToken(null);
        setUser(null);
        setIsAuthenticated(false);
    };

    return (
        <AuthContext.Provider value={{ isAuthenticated, user, token, login, signup, logout }}>
            {children}
        </AuthContext.Provider>
    );
};

export const useAuth = () => useContext(AuthContext);
