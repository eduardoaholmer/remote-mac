import { useState, type ReactNode } from 'react'
import { ControlCard } from '@/features/control/ControlCard'
import type { Access } from '@/stores/connection'

/**
 * Mostra o conteúdo só com o acesso liberado. Uma queda não apaga o que já estava na tela.
 * Bloquear, sim: pode ser sigiloso.
 */
export function AccessGate({ access, children }: { access: Access; children: ReactNode }) {
  const [wasReady, setWasReady] = useState(false)
  const isReady = access === 'ready' || (access === 'waiting' && wasReady)
  if (isReady !== wasReady) setWasReady(isReady)

  if (!isReady) {
    return (
      <div className="space-y-2 px-4 pt-2">
        <ControlCard />
        <p role="status" className="px-1 text-[14px] leading-snug text-muted">
          {access === 'waiting' ? 'Sem conexão com o Mac.' : access}
        </p>
      </div>
    )
  }
  return (
    <>
      {access === 'waiting' && (
        <p role="status" className="shrink-0 px-5 pt-2 text-[14px] text-warn">
          Sem conexão com o Mac.
        </p>
      )}
      {children}
    </>
  )
}
