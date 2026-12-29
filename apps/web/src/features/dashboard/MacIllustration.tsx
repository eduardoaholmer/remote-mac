import type { ConnectionStatus } from '@/types/connection'

const SCREEN_GLOW: Record<ConnectionStatus, string> = {
  disconnected: 'transparent',
  connecting: 'rgb(245 245 245 / 0.10)',
  connected: 'rgb(95 201 138 / 0.24)',
  reconnecting: 'rgb(245 245 245 / 0.10)',
  error: 'rgb(240 113 106 / 0.24)',
  'permission-required': 'rgb(229 180 84 / 0.22)',
}

/** O MacBook da tela inicial. A tela dele acende conforme o estado da conexão. */
export function MacIllustration({ status }: { status: ConnectionStatus }) {
  const searching = status === 'connecting' || status === 'reconnecting'
  return (
    <svg viewBox="0 0 260 158" className="w-full max-w-65 short:max-w-48" aria-hidden>
      <defs>
        <radialGradient id="glow" cx="50%" cy="100%" r="95%">
          <stop offset="0" stopColor={SCREEN_GLOW[status]} />
          <stop offset="1" stopColor="transparent" />
        </radialGradient>
        <linearGradient id="deck" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#3a3e46" />
          <stop offset="1" stopColor="#1d2025" />
        </linearGradient>
        <linearGradient id="beam">
          <stop offset="0" stopColor="#f5f5f5" stopOpacity="0" />
          <stop offset="0.5" stopColor="#f5f5f5" stopOpacity="0.22" />
          <stop offset="1" stopColor="#f5f5f5" stopOpacity="0" />
        </linearGradient>
        <clipPath id="screen">
          <rect x="35" y="9" width="190" height="122" rx="6" />
        </clipPath>
      </defs>
      <rect x="29" y="3" width="202" height="136" rx="11" fill="#14161a" stroke="#3a3e46" strokeWidth="1.25" />
      <g clipPath="url(#screen)">
        <rect x="35" y="9" width="190" height="122" fill="#0b0c0f" />
        <rect x="35" y="9" width="190" height="122" fill="url(#glow)" />
        {searching && <rect className="animate-seek" x="35" y="9" width="70" height="122" fill="url(#beam)" />}
        <path d="M112 9h36v4a4 4 0 0 1-4 4h-28a4 4 0 0 1-4-4z" fill="#14161a" />
        <path
          d="M122 55v31l8-7.5 5.2 11.6 5-2.2-5.2-11.5h10.8z"
          fill={status === 'connected' ? '#d4ff24' : 'none'}
          stroke={status === 'connected' ? '#d4ff24' : '#92969f'}
          strokeOpacity={status === 'connected' ? 1 : 0.55}
          strokeWidth="1.5"
          strokeLinejoin="round"
        />
      </g>
      <path d="M4 139h252v4c0 6-5 10-12 10H16c-7 0-12-4-12-10z" fill="url(#deck)" />
      <path d="M108 139h44c0 3-2 5-5 5h-34c-3 0-5-2-5-5z" fill="#08090b" fillOpacity="0.6" />
    </svg>
  )
}
