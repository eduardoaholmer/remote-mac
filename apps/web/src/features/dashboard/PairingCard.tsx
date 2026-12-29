import { useState, type SubmitEvent } from 'react'
import { remote } from '@/services/remote'
import { useConnection } from '@/stores/connection'

const CODE_LENGTH = 6

export function PairingCard() {
  const [code, setCode] = useState('')
  const busy = useConnection((s) => s.link === 'connecting')

  const submit = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault()
    if (code.length !== CODE_LENGTH || busy) return
    remote.pair(code)
    setCode('')
  }

  // Sem HTTPS o navegador não libera a criptografia usada na autenticação.
  if (!window.isSecureContext) {
    return (
      <p className="rounded-2xl bg-surface p-4 text-[15px] leading-snug">
        Para parear, abra o app pelo endereço <strong>https</strong> que aparece no menu do Remote Mac, no Mac.
      </p>
    )
  }

  return (
    <form onSubmit={submit} className="rounded-2xl bg-surface p-4">
      <label htmlFor="pairing-code" className="block text-[17px] font-semibold">
        Parear com o Mac
      </label>
      <p className="mt-1 text-[14px] leading-snug text-muted">
        No Mac, clique na setinha da barra de menus e em Parear um iPhone. Digite aqui o código.
      </p>
      <div className="mt-4 flex gap-2">
        <input
          id="pairing-code"
          value={code}
          onChange={(event) => setCode(event.target.value.replace(/\D/g, '').slice(0, CODE_LENGTH))}
          inputMode="numeric"
          autoComplete="off"
          enterKeyHint="go"
          placeholder="000000"
          className="h-13 min-w-0 flex-1 rounded-xl bg-raised text-center text-[24px] font-semibold tracking-[0.3em] tabular-nums placeholder:text-muted/40"
        />
        <button
          type="submit"
          disabled={code.length !== CODE_LENGTH || busy}
          className="pressable h-13 rounded-xl bg-accent px-5 text-[16px] font-semibold text-bg disabled:bg-raised disabled:text-muted"
        >
          {busy ? 'Pareando' : 'Parear'}
        </button>
      </div>
    </form>
  )
}
