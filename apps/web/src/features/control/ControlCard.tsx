import type { ControlState } from '@remote-mac/protocol'
import { remote } from '@/services/remote'
import { useConnection } from '@/stores/connection'

const TEXT: Record<ControlState['state'], { title: string; body: string; action?: string }> = {
  unconfigured: {
    title: 'Falta cadastrar o Face ID',
    body: 'No Mac, clique na setinha da barra de menus e em Cadastrar Face ID. Depois volte aqui.',
  },
  enrolling: {
    title: 'Cadastrar o Face ID',
    body: 'O iPhone vai criar uma chave protegida pelo seu rosto. O Mac autorizou este cadastro por 2 minutos.',
    action: 'Cadastrar',
  },
  locked: {
    title: 'Controle bloqueado',
    body: 'Confirme com o Face ID para controlar o Mac.',
    action: 'Liberar com Face ID',
  },
  unlocked: {
    title: 'Controle liberado',
    body: 'Bloqueia sozinho após 10 minutos sem uso.',
    action: 'Bloquear agora',
  },
}

export function ControlCard() {
  const { link, control, confirming, controlProblem } = useConnection()
  if (link !== 'connected' || !control) return null
  const { title, body, action } = TEXT[control.state]
  const unlocked = control.state === 'unlocked'

  return (
    <section aria-label="Controle do Mac" className="rounded-2xl bg-surface p-4">
      <h2 className="text-[17px] font-semibold">{title}</h2>
      <p className="mt-1 text-[14px] leading-snug text-muted">{body}</p>
      {controlProblem && (
        <p role="alert" className="mt-2 text-[14px] leading-snug wrap-anywhere text-danger">
          {controlProblem}
        </p>
      )}
      {action && (
        <button
          type="button"
          disabled={confirming}
          onClick={() => (unlocked ? remote.lock() : void remote.confirmIdentity())}
          className={`pressable mt-4 h-12 w-full rounded-xl text-[16px] font-semibold disabled:bg-raised disabled:text-muted ${unlocked ? 'bg-raised' : 'bg-accent text-bg'}`}
        >
          {confirming ? 'Aguardando o Face ID' : action}
        </button>
      )}
    </section>
  )
}
