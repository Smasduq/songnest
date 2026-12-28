import { useEffect, useRef, useState } from 'react'

export function useScrollProgress(offset = 0.2) {
  const ref = useRef<HTMLElement>(null)
  const [progress, setProgress] = useState(0)

  useEffect(() => {
    const el = ref.current
    if (!el) return
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      setProgress(1)
      return
    }

    let raf = 0
    const update = () => {
      const rect = el.getBoundingClientRect()
      const vh = window.innerHeight
      const start = vh * (1 - offset)
      const end = -rect.height * offset
      const raw = 1 - (rect.top - end) / (start - end)
      setProgress(Math.max(0, Math.min(1, raw)))
      raf = requestAnimationFrame(update)
    }
    raf = requestAnimationFrame(update)
    return () => cancelAnimationFrame(raf)
  }, [offset])

  return { ref, progress }
}
