import { useCallback, useRef, useState } from 'react'

interface TiltState {
  rotateX: number
  rotateY: number
  scale: number
}

const INITIAL: TiltState = { rotateX: 0, rotateY: 0, scale: 1 }

export function useTilt(maxDeg = 8) {
  const ref = useRef<HTMLElement>(null)
  const [tilt, setTilt] = useState(INITIAL)
  const raf = useRef(0)

  const onMove = useCallback(
    (e: React.MouseEvent) => {
      const el = ref.current
      if (!el) return
      cancelAnimationFrame(raf.current)
      raf.current = requestAnimationFrame(() => {
        const rect = el.getBoundingClientRect()
        const x = (e.clientX - rect.left) / rect.width - 0.5
        const y = (e.clientY - rect.top) / rect.height - 0.5
        setTilt({
          rotateX: -y * maxDeg,
          rotateY: x * maxDeg,
          scale: 1.02,
        })
      })
    },
    [maxDeg],
  )

  const onLeave = useCallback(() => {
    cancelAnimationFrame(raf.current)
    setTilt(INITIAL)
  }, [])

  const style: React.CSSProperties = {
    transform: `perspective(800px) rotateX(${tilt.rotateX}deg) rotateY(${tilt.rotateY}deg) scale(${tilt.scale})`,
    transition: tilt.scale === 1 ? 'transform 0.5s cubic-bezier(0.16, 1, 0.3, 1)' : 'none',
  }

  return { ref, style, onMove, onLeave }
}
