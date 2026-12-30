import { memo } from 'react'
import { useInView } from '../hooks/useInView.ts'
import { useScrollProgress } from '../hooks/useScrollProgress.ts'

const STEPS = [
  {
    num: '1',
    title: 'Find the song',
    body: 'Search by title or artist. Song info comes from a public catalog.',
  },
  {
    num: '2',
    title: 'It finds the audio',
    body: 'The app automatically finds a playable source for each song.',
  },
  {
    num: '3',
    title: 'Save it',
    body: "Songs download to your device. They're yours to keep and play offline.",
  },
]

function HowItWorks() {
  const { ref, visible } = useInView()
  const { ref: imgRef, progress } = useScrollProgress(0.3)
  const imgY = (1 - progress) * 40
  const imgScale = 0.92 + progress * 0.08
  const imgRotateX = (1 - progress) * 6

  return (
    <section
      ref={ref as React.RefObject<HTMLElement>}
      id="how-it-works"
      className="mx-auto max-w-5xl scroll-mt-20 px-4 py-20"
      aria-labelledby="how-heading"
    >
      <div className={`section-line mx-auto mb-16 w-full max-w-xs ${visible ? 'animate-line-grow' : 'scale-x-0'}`} />
      <h2
        id="how-heading"
        className={`text-center text-[28px] font-extrabold tracking-tight ${visible ? 'animate-slide-up' : 'opacity-0'}`}
      >
        How it works
      </h2>
      <div className="perspective-container relative mt-12 grid gap-4 md:grid-cols-3">
        {/* Connecting line behind the step cards */}
        <div
          className={`hidden md:block connect-line transition-all duration-[1.2s] ease-out ${
            visible ? 'opacity-100 scale-x-100' : 'opacity-0 scale-x-0'
          }`}
          style={{ transformOrigin: 'left', transitionDelay: '400ms' }}
        />
        {STEPS.map((s, i) => (
          <article
            key={s.num}
            className={`surface relative overflow-hidden p-6 ${visible ? `animate-fade-up stagger-${i + 1}` : 'opacity-0'}`}
          >
            <div className="relative z-10">
              <div className="glow-badge flex size-10 items-center justify-center rounded-full bg-[var(--muted)] ring-1 ring-[var(--border)] text-[15px] font-extrabold text-[var(--foreground)]">
                {s.num}
              </div>
              <h3 className="mt-4 text-[15px] font-bold">{s.title}</h3>
              <p className="mt-1.5 text-[13px] leading-relaxed text-[var(--muted-foreground)]">{s.body}</p>
            </div>
          </article>
        ))}
      </div>

      {/* 3D parallax screenshot */}
      <div
        ref={imgRef as React.RefObject<HTMLDivElement>}
        className="perspective-container mt-10"
      >
        <figure
          className="overflow-hidden rounded-[16px] border border-[var(--border)] will-change-transform"
          style={{
            transform: `perspective(1000px) translateY(${imgY}px) scale(${imgScale}) rotateX(${imgRotateX}deg)`,
            transition: 'none',
            boxShadow: `0 ${20 + progress * 20}px ${40 + progress * 40}px rgba(0,0,0,${0.3 + progress * 0.3}), 0 0 ${progress * 60}px rgba(181,179,192,${progress * 0.04})`,
          }}
        >
          <img
            src="/screenshot-library.png"
            alt="Songnest desktop library view"
            loading="lazy"
            className="h-auto w-full"
            width={1920}
            height={1080}
          />
          <figcaption className="bg-[var(--card)] px-4 py-2.5 text-[12px] text-[var(--muted-foreground)]">
            Desktop library view — your songs in one place.
          </figcaption>
        </figure>
      </div>
    </section>
  )
}

export default memo(HowItWorks)
