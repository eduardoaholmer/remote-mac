import { useEffect, useRef, useState } from 'react'
import { remote } from '@/services/remote'

/** Enquanto o app estiver aberto, cada ícone vem do Mac uma vez só. */
const cache = new Map<string, string>()

/** Pede o ícone quando ele está para aparecer: no 4G, dezenas de uma vez pesariam. */
export function AppIcon({ id }: { id: string }) {
  const [source, setSource] = useState(() => cache.get(id))
  const holder = useRef<HTMLSpanElement>(null)

  useEffect(() => {
    const element = holder.current
    if (source || !element) return
    let isActive = true
    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return
        observer.disconnect()
        remote.request({ type: 'apps.icon', payload: { id } }, 'apps.icon').then(
          ({ png }) => {
            const url = `data:image/png;base64,${png}`
            cache.set(id, url)
            if (isActive) setSource(url)
          },
          () => undefined, // Sem ícone, o quadrado vazio fica no lugar.
        )
      },
      { rootMargin: '200px' },
    )
    observer.observe(element)
    return () => {
      isActive = false
      observer.disconnect()
    }
  }, [id, source])

  return (
    <span ref={holder} className={`size-10 shrink-0 rounded-[10px] ${source ? '' : 'bg-raised'}`}>
      {source && <img src={source} alt="" className="size-full" />}
    </span>
  )
}
