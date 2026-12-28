import { memo, useEffect, useMemo, useRef, useState } from 'react'
import { ArrowDownToLine, MessagesSquare } from 'lucide-react'
import {
  detectPlatform,
  formatBytes,
  pickAssetForPlatform,
  WHATSAPP_URL,
  type Release,
} from '../lib/releases.ts'
import { computeStats, formatCount } from '../lib/stats.ts'

interface Props {
  latest: Release | null
  loading: boolean
  error: string | null
  releases: Release[]
}

const PLATFORM_LABEL: Record<string, string> = {
  'macos-arm64': 'Mac',
  'macos-x64': 'Mac',
  windows: 'Windows',
  linux: 'Linux',
  android: 'Android',
}

function useCountUp(target: number, duration = 1800, start = false): number {
  const [value, setValue] = useState(0)
  const ref = useRef<number>(0)
  useEffect(() => {
    if (!start || target <= 0) return
    const startTime = performance.now()
    function tick(now: number) {
      const elapsed = now - startTime
      const progress = Math.min(elapsed / duration, 1)
      const eased = 1 - Math.pow(1 - progress, 3)
      setValue(Math.round(eased * target))
      if (progress < 1) ref.current = requestAnimationFrame(tick)
    }
    ref.current = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(ref.current)
  }, [target, duration, start])
  return value
}

function Hero({ latest, loading, error, releases }: Props) {
  const platform = detectPlatform()
  const asset = latest ? pickAssetForPlatform(latest.assets, platform) : null
  const stats = useMemo(() => computeStats(releases), [releases])
  const pending = loading || error !== null
  const platformName = (platform && PLATFORM_LABEL[platform]) ?? 'your device'
  const [mounted, setMounted] = useState(false)

  const animatedDownloads = useCountUp(stats.totalDownloads, 2000, mounted && !pending)

  useEffect(() => {
    const t = setTimeout(() => setMounted(true), 100)
    return () => clearTimeout(t)
  }, [])

  return (
    <section className="relative mx-auto max-w-5xl px-4 pt-28 pb-24 md:pt-36" aria-labelledby="hero-heading">
      <div className="perspective-container relative flex flex-col items-center text-center">
        {/* Radial bloom behind logo */}
        <div
          className={`relative mb-8 transition-all duration-[1.4s] ease-out ${
            mounted
              ? 'opacity-100 translate-y-0 scale-100'
              : 'opacity-0 translate-y-12 scale-50'
          }`}
          style={{ transformStyle: 'preserve-3d' }}
        >
          <div className="bloom">
            <img
              src="/songnest-logo.png"
              alt="Songnest logo"
              width={88}
              height={88}
              className="relative z-10 size-22 rounded-[22px] object-cover ring-1 ring-[var(--border)] animate-float"
              style={{
                boxShadow: '0 20px 60px rgba(0,0,0,0.5), 0 0 100px rgba(181,179,192,0.08)',
              }}
            />
          </div>
        </div>

        {/* Word-by-word reveal heading */}
        <h1
          id="hero-heading"
          className="max-w-3xl text-[clamp(36px,6vw,68px)] leading-[1.05] font-extrabold tracking-[-0.04em]"
          style={{ perspective: '600px' }}
        >
          {['Your', 'music.'].map((word, i) => (
            <span
              key={word}
              className={`inline-block overflow-hidden ${mounted ? 'animate-word-reveal' : 'opacity-0'}`}
              style={{ animationDelay: `${400 + i * 180}ms` }}
            >
              {word}&nbsp;
            </span>
          ))}
          <br />
          {['Free', 'forever.'].map((word, i) => (
            <span
              key={word}
              className={`inline-block overflow-hidden text-[var(--muted-foreground)] ${mounted ? 'animate-word-reveal' : 'opacity-0'}`}
              style={{ animationDelay: `${700 + i * 180}ms` }}
            >
              {word}&nbsp;
            </span>
          ))}
        </h1>

        {/* Animated divider line — grows from center */}
        <div
          className={`mt-7 h-px w-28 ${mounted ? 'animate-line-grow' : 'scale-x-0'}`}
          style={{
            animationDelay: '1000ms',
            background: 'linear-gradient(90deg, transparent, rgba(181,179,192,0.4), rgba(246,245,242,0.2), rgba(181,179,192,0.4), transparent)',
            boxShadow: '0 0 12px rgba(181,179,192,0.15)',
          }}
        />

        <p
          className={`mt-7 max-w-md text-[16px] leading-relaxed text-[var(--muted-foreground)] transition-all duration-[0.9s] ease-out ${
            mounted ? 'opacity-100 translate-y-0' : 'opacity-0 translate-y-8'
          }`}
          style={{ transitionDelay: '900ms', filter: mounted ? 'blur(0)' : 'blur(4px)' }}
        >
          Search any song, save it, play it — on your phone or computer.
          No account needed. No subscription.
        </p>

        {/* CTA buttons with glow */}
        <div
          className={`mt-10 flex flex-col items-center gap-3 sm:flex-row transition-all duration-[0.9s] ease-out ${
            mounted ? 'opacity-100 translate-y-0' : 'opacity-0 translate-y-10'
          }`}
          style={{ transitionDelay: '1100ms', filter: mounted ? 'blur(0)' : 'blur(4px)' }}
        >
          {loading ? (
            <div className="h-12 w-64 animate-pulse rounded-full bg-[var(--muted)]" aria-label="Loading download" />
          ) : asset ? (
            <a
              href={asset.browser_download_url}
              className="pill-btn pill-btn-primary px-8 py-3.5 text-[15px] animate-glow-pulse"
              style={{
                boxShadow: '0 4px 30px rgba(246,245,242,0.08), 0 0 80px rgba(246,245,242,0.03)',
                animationDelay: '2s',
              }}
            >
              <ArrowDownToLine className="size-[18px]" aria-hidden="true" />
              Download for {platformName}
              {asset.size > 0 ? (
                <span className="font-medium opacity-50">({formatBytes(asset.size)})</span>
              ) : null}
            </a>
          ) : (
            <a
              href="#download"
              className="pill-btn pill-btn-primary px-8 py-3.5 text-[15px] animate-glow-pulse"
              style={{
                boxShadow: '0 4px 30px rgba(246,245,242,0.08), 0 0 80px rgba(246,245,242,0.03)',
                animationDelay: '2s',
              }}
            >
              <ArrowDownToLine className="size-[18px]" aria-hidden="true" />
              Download Songnest
            </a>
          )}
          <a href="#download" className="pill-btn pill-btn-ghost px-6 py-3.5 text-[14px]">
            Other platforms
          </a>
        </div>

        {/* Stats ribbon with counter animation */}
        <div
          className={`mt-8 flex flex-wrap items-center justify-center gap-4 text-[13px] text-[var(--muted-foreground)] transition-all duration-[0.9s] ease-out ${
            mounted ? 'opacity-100 translate-y-0' : 'opacity-0 translate-y-6'
          }`}
          style={{ transitionDelay: '1400ms' }}
        >
          <span className={mounted ? 'animate-count-up' : 'opacity-0'} style={{ animationDelay: '1500ms' }}>
            Free &amp; open source
          </span>
          <span className="text-[var(--border)]">·</span>
          <span className={`tabular-nums ${mounted ? 'animate-count-up' : 'opacity-0'}`} style={{ animationDelay: '1700ms' }}>
            {pending ? '—' : `${formatCount(animatedDownloads)} downloads`}
          </span>
          <span className="text-[var(--border)]">·</span>
          <a
            href={WHATSAPP_URL}
            target="_blank"
            rel="noreferrer"
            className={`inline-flex items-center gap-1.5 transition-colors hover:text-[var(--foreground)] ${mounted ? 'animate-count-up' : 'opacity-0'}`}
            style={{ animationDelay: '1900ms' }}
          >
            <MessagesSquare className="size-3.5" aria-hidden="true" />
            Community
          </a>
        </div>
      </div>
    </section>
  )
}

export default memo(Hero)
