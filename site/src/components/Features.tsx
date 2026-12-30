import { memo, useCallback, useRef } from 'react'
import { Activity, Heart, ListMusic, MonitorSmartphone, Play, ShieldCheck } from 'lucide-react'
import { useInView } from '../hooks/useInView.ts'

const FEATURES = [
  {
    icon: ListMusic,
    title: 'Search any song',
    body: 'Find any track instantly. Like songs to build your personal library.',
  },
  {
    icon: Play,
    title: 'Play your music',
    body: 'Stream or play downloaded songs. Your library, your rules.',
  },
  {
    icon: Heart,
    title: 'Auto-downloads',
    body: 'Songs you like get saved automatically. Listen offline anytime.',
  },
  {
    icon: Activity,
    title: 'Health check',
    body: 'Everything you need to know about how the app is running, in one screen.',
  },
  {
    icon: MonitorSmartphone,
    title: 'Phone and computer',
    body: 'Works on Android, Windows, Mac, and Linux. Same experience everywhere.',
  },
  {
    icon: ShieldCheck,
    title: 'Private by default',
    body: "Your music stays on your device. Nothing is uploaded. You're in control.",
  },
]

function TiltCard({ children, className }: { children: React.ReactNode; className?: string }) {
  const cardRef = useRef<HTMLDivElement>(null)
  const raf = useRef(0)

  const onMove = useCallback((e: React.MouseEvent) => {
    const el = cardRef.current
    if (!el) return
    cancelAnimationFrame(raf.current)
    raf.current = requestAnimationFrame(() => {
      const rect = el.getBoundingClientRect()
      const x = (e.clientX - rect.left) / rect.width - 0.5
      const y = (e.clientY - rect.top) / rect.height - 0.5
      el.style.transform = `perspective(800px) rotateX(${-y * 10}deg) rotateY(${x * 10}deg) scale(1.02)`
      el.style.transition = 'none'
      el.style.borderColor = 'rgba(181, 179, 192, 0.25)'
      el.style.boxShadow = `0 0 30px rgba(181,179,192,0.08), 0 0 60px rgba(181,179,192,0.03), 0 20px 40px rgba(0,0,0,0.3)`
      const shine = el.querySelector<HTMLElement>('[data-shine]')
      if (shine) {
        shine.style.opacity = '1'
        shine.style.background = `radial-gradient(circle at ${(x + 0.5) * 100}% ${(y + 0.5) * 100}%, rgba(246,245,242,0.1), transparent 60%)`
      }
    })
  }, [])

  const onLeave = useCallback(() => {
    cancelAnimationFrame(raf.current)
    const el = cardRef.current
    if (!el) return
    el.style.transform = ''
    el.style.transition = 'transform 0.6s cubic-bezier(0.16, 1, 0.3, 1), border-color 0.4s ease, box-shadow 0.4s ease'
    el.style.borderColor = ''
    el.style.boxShadow = ''
    const shine = el.querySelector<HTMLElement>('[data-shine]')
    if (shine) shine.style.opacity = '0'
  }, [])

  return (
    <div
      ref={cardRef}
      className={`surface glow-card relative overflow-hidden ${className ?? ''}`}
      onMouseMove={onMove}
      onMouseLeave={onLeave}
    >
      <div data-shine className="pointer-events-none absolute inset-0 z-10 opacity-0 transition-opacity duration-300" />
      {children}
    </div>
  )
}

function Features() {
  const { ref, visible } = useInView()

  return (
    <section
      ref={ref as React.RefObject<HTMLElement>}
      id="features"
      className="mx-auto max-w-5xl scroll-mt-20 px-4 py-20"
      aria-labelledby="features-heading"
    >
      <div className={`section-line mx-auto mb-16 w-full max-w-xs ${visible ? 'animate-line-grow' : 'scale-x-0'}`} />
      <h2
        id="features-heading"
        className={`text-center text-[28px] font-extrabold tracking-tight ${visible ? 'animate-slide-up' : 'opacity-0'}`}
      >
        What it does
      </h2>
      <p className={`mx-auto mt-3 max-w-md text-center text-[14px] text-[var(--muted-foreground)] ${visible ? 'animate-slide-up stagger-2' : 'opacity-0'}`}>
        Simple and focused — a music player that just works.
      </p>
      <div className="perspective-container mt-12 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {FEATURES.map((f, i) => (
          <TiltCard
            key={f.title}
            className={`p-6 ${visible ? `animate-fade-up stagger-${Math.min(i + 1, 6)}` : 'opacity-0'}`}
          >
            <div className="relative z-20">
              <div className="glow-badge flex size-11 items-center justify-center rounded-[12px] bg-[var(--muted)] ring-1 ring-[var(--border)]">
                <f.icon className="size-[18px] text-[var(--accent)]" aria-hidden="true" />
              </div>
              <h3 className="mt-4 text-[15px] font-bold">{f.title}</h3>
              <p className="mt-1.5 text-[13px] leading-relaxed text-[var(--muted-foreground)]">{f.body}</p>
            </div>
          </TiltCard>
        ))}
      </div>
    </section>
  )
}

export default memo(Features)
