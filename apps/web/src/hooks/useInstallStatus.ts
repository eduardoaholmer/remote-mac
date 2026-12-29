import { useEffect, useState } from 'react'

export type OfflineStatus = 'ready' | 'pending' | 'needs-https' | 'unsupported'

const isStandalone = () => window.matchMedia('(display-mode: standalone)').matches

/** Situação real da instalação neste aparelho, lida do navegador. */
export function useInstallStatus(): { installed: boolean; offline: OfflineStatus } {
  const [installed] = useState(isStandalone)
  const [offline, setOffline] = useState<OfflineStatus>(() => {
    if (!window.isSecureContext) return 'needs-https'
    return 'serviceWorker' in navigator ? 'pending' : 'unsupported'
  })

  useEffect(() => {
    if (!window.isSecureContext || !('serviceWorker' in navigator)) return
    let active = true
    void navigator.serviceWorker.ready.then(() => {
      if (active) setOffline('ready')
    })
    return () => {
      active = false
    }
  }, [])

  return { installed, offline }
}
