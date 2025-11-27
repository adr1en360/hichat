import { create } from 'zustand';

interface SettingsState {
    useBluetooth: boolean;
    useNostr: boolean;
    displayName: string;

    setUseBluetooth: (v: boolean) => void;
    setUseNostr: (v: boolean) => void;
    setDisplayName: (n: string) => void;
}

export const useSettingsStore = create<SettingsState>((set) => ({
    useBluetooth: true,
    useNostr: true,
    displayName: 'Anon',

    setUseBluetooth: (v) => set({ useBluetooth: v }),
    setUseNostr: (v) => set({ useNostr: v }),
    setDisplayName: (n) => set({ displayName: n }),
}));
