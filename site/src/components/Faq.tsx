import { memo } from 'react'
import { useInView } from '../hooks/useInView.ts'

const FAQ = [
  {
    q: 'Is Songnest free?',
    a: "Yes, 100% free and open source. No subscriptions, no ads, no hidden costs.",
  },
  {
    q: 'Which download do I pick?',
    a: 'Just tap the download button — the site detects your device automatically. For Android, the first option is matched to your phone.',
  },
  {
    q: 'Does this site play music?',
    a: 'No — this site is just for downloading the app. You listen to music inside Songnest after installing it.',
  },
  {
    q: 'Is there an iPhone version?',
    a: "Not yet — we're working on it. For now, Songnest works on Android, Windows, Mac, and Linux.",
  },
]

function Faq() {
  const { ref, visible } = useInView()

  return (
    <section
      ref={ref as React.RefObject<HTMLElement>}
      id="faq"
      className="mx-auto max-w-5xl scroll-mt-20 px-4 py-20"
      aria-labelledby="faq-heading"
    >
      <div className={`section-line mx-auto mb-16 w-full max-w-xs ${visible ? 'animate-line-grow' : 'scale-x-0'}`} />
      <h2
        id="faq-heading"
        className={`text-center text-[28px] font-extrabold tracking-tight ${visible ? 'animate-slide-up' : 'opacity-0'}`}
      >
        Questions
      </h2>
      <div className="perspective-container mx-auto mt-12 max-w-3xl grid gap-4 md:grid-cols-2">
        {FAQ.map((item, i) => (
          <article
            key={item.q}
            className={`surface relative overflow-hidden p-6 ${visible ? `animate-fade-up stagger-${i + 1}` : 'opacity-0'}`}
          >
            <div className="relative z-10">
              <h3 className="text-[14px] font-bold">{item.q}</h3>
              <p className="mt-2 text-[13px] leading-relaxed text-[var(--muted-foreground)]">{item.a}</p>
            </div>
          </article>
        ))}
      </div>
      <div className={`mx-auto mt-4 max-w-3xl surface-static p-6 ${visible ? 'animate-fade-up stagger-5' : 'opacity-0'}`}>
        <p className="text-[14px] font-bold">Responsible use</p>
        <p className="mt-1.5 text-[13px] leading-relaxed text-[var(--muted-foreground)]">
          Songnest doesn&apos;t host or distribute any music — it&apos;s a player. Use sources
          you&apos;re allowed to use. Not affiliated with any streaming service.
        </p>
      </div>
    </section>
  )
}

export default memo(Faq)
