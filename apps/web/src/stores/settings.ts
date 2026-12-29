import type { ScreenQuality } from '@remote-mac/protocol'
import { create } from 'zustand'
import { persist } from 'zustand/middleware'

export interface TrackpadSettings {
  /** Multiplicador base do cursor. */
  sensitivity: number
  /** Quanto o cursor acelera em movimentos rápidos. 0 desliga. */
  acceleration: number
  scrollSpeed: number
  naturalScroll: boolean
  tapToClick: boolean
}

export const DEFAULT_TRACKPAD: TrackpadSettings = {
  sensitivity: 1.4,
  acceleration: 0.5,
  scrollSpeed: 1,
  naturalScroll: true,
  tapToClick: true,
}

interface SettingsState {
  trackpad: TrackpadSettings
  screenQuality: ScreenQuality
  /** Tamanho da letra no terminal, em pixels. */
  terminalFontSize: number
  setScreenQuality: (quality: ScreenQuality) => void
  setTerminalFontSize: (size: number) => void
  updateTrackpad: (patch: Partial<TrackpadSettings>) => void
  resetTrackpad: () => void
}

export const useSettings = create<SettingsState>()(
  persist(
    (set) => ({
      trackpad: DEFAULT_TRACKPAD,
      screenQuality: 'balanced',
      terminalFontSize: 12,
      setScreenQuality: (screenQuality) => set({ screenQuality }),
      setTerminalFontSize: (terminalFontSize) => set({ terminalFontSize }),
      updateTrackpad: (patch) => set((s) => ({ trackpad: { ...s.trackpad, ...patch } })),
      resetTrackpad: () => set({ trackpad: DEFAULT_TRACKPAD }),
    }),
    {
      name: 'remote-mac.settings',
      version: 2,
      // A versão 1 também guardava um apelido do Mac. O nome agora vem do próprio Mac.
      migrate: (saved) => ({ trackpad: (saved as { trackpad: TrackpadSettings }).trackpad }),
    },
  ),
)
