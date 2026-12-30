import { memo, useMemo } from 'react'

function Particles() {
  const dots = useMemo(() => {
    const items: { left: string; size: number; delay: number; duration: number; opacity: number }[] = []
    for (let i = 0; i < 20; i++) {
      items.push({
        left: `${Math.random() * 100}%`,
        size: 1.5 + Math.random() * 2.5,
        delay: Math.random() * 15,
        duration: 12 + Math.random() * 18,
        opacity: 0.15 + Math.random() * 0.35,
      })
    }
    return items
  }, [])

  return (
    <div className="particles" aria-hidden="true">
      {dots.map((d, i) => (
        <div
          key={i}
          className="particle"
          style={{
            left: d.left,
            width: d.size,
            height: d.size,
            animationDuration: `${d.duration}s`,
            animationDelay: `${d.delay}s`,
            opacity: d.opacity,
          }}
        />
      ))}
    </div>
  )
}

export default memo(Particles)
