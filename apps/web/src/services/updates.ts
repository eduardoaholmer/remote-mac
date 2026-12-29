import { useConnection } from '@/stores/connection'

/**
 * O app abre com a versão guardada no iPhone e baixa a nova em segundo plano. Quando ela assume,
 * recarrega. Com o controle liberado espera o app sair da tela, porque recarregar pede o Face ID.
 */
export function reloadOnUpdate(): void {
  // Sem controlador é a primeira visita: não há versão antiga na tela.
  if (!('serviceWorker' in navigator) || !navigator.serviceWorker.controller) return
  navigator.serviceWorker.addEventListener(
    'controllerchange',
    () => {
      const { control, confirming } = useConnection.getState()
      if (control?.state !== 'unlocked' && !confirming) return window.location.reload()
      document.addEventListener('visibilitychange', () => window.location.reload(), { once: true })
    },
    { once: true },
  )
}
