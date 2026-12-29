const AGENT_WEB_PORT = '8765'
const AGENT_SOCKET_PORT = '8766'

/** Aberto direto no Mac, o WebSocket fica na porta ao lado. Pelo Tailscale, no mesmo endereço em /ws. */
export function resolveSocketUrl({ protocol, hostname, host, port }: Location | URL): string {
  if (port === AGENT_WEB_PORT) return `ws://${hostname}:${AGENT_SOCKET_PORT}/`
  return `${protocol === 'https:' ? 'wss' : 'ws'}://${host}/ws`
}
