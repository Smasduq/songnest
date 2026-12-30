import { memo, useCallback, useRef, useState } from 'react'
import { Apple, ArrowDownToLine, ChevronDown, Monitor, Smartphone } from 'lucide-react'
import {
  classifyAsset,
  formatBytes,
  isDownloadableAsset,
  isUpdateBundle,
  pickAndroidAsset,
  detectAndroidAbi,
  sortAssets,
  type Release,
} from '../lib/releases.ts'
import { useInView } from '../hooks/useInView.ts'

interface Props {
  latest: Release | null
  loading: boolean
  error: string | null
}

interface PlatformCard {
  key: string
  icon: typeof Monitor
  title: string
  subtitle: string
  osKeys: string[]
}

const PLATFORMS: PlatformCard[] = [
  { key: 'android', icon: Smartphone, title: 'Android', subtitle: 'Works on most phones', osKeys: ['android'] },
  { key: 'windows', icon: Monitor, title: 'Windows', subtitle: '10 and newer', osKeys: ['windows'] },
  { key: 'macos', icon: Apple, title: 'macOS', subtitle: 'Apple Silicon & Intel', osKeys: ['macos-arm64', 'macos-x64', 'macos'] },
  { key: 'linux', icon: Monitor, title: 'Linux', subtitle: 'AppImage, .deb, or .rpm', osKeys: ['linux'] },
]

function friendlyName(filename: string, group: string): string {
  if (group === 'android') {
    if (filename.includes('arm64')) return 'Modern phones (arm64)'
    if (filename.includes('armv7')) return 'Older phones (32-bit)'
    if (filename.includes('universal')) return 'Universal (all phones)'
    return filename
  }
  if (filename.endsWith('.dmg') && filename.includes('aarch64')) return 'Apple Silicon (.dmg)'
  if (filename.endsWith('.dmg') && (filename.includes('x64') || filename.includes('x86'))) return 'Intel Mac (.dmg)'
  if (filename.endsWith('.dmg')) return 'Mac (.dmg)'
  if (filename.endsWith('.exe')) return 'Windows installer (.exe)'
  if (filename.endsWith('.msi')) return 'Windows installer (.msi)'
  if (filename.endsWith('.AppImage')) return 'AppImage (all distros)'
  if (filename.endsWith('.deb')) return 'Debian / Ubuntu (.deb)'
  if (filename.endsWith('.rpm')) return 'Fedora / RHEL (.rpm)'
  return filename
}

function TiltPlatform({ children, className }: { children: React.ReactNode; className?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  const raf = useRef(0)

  const onMove = useCallback((e: React.MouseEvent) => {
    const el = ref.current
    if (!el) return
    cancelAnimationFrame(raf.current)
    raf.current = requestAnimationFrame(() => {
      const rect = el.getBoundingClientRect()
      const x = (e.clientX - rect.left) / rect.width - 0.5
      const y = (e.clientY - rect.top) / rect.height - 0.5
      el.style.transform = `perspective(800px) rotateX(${-y * 8}deg) rotateY(${x * 8}deg) scale(1.02)`
      el.style.transition = 'none'
    })
  }, [])

  const onLeave = useCallback(() => {
    cancelAnimationFrame(raf.current)
    const el = ref.current
    if (!el) return
    el.style.transform = ''
    el.style.transition = 'transform 0.6s cubic-bezier(0.16, 1, 0.3, 1)'
  }, [])

  return (
    <div ref={ref} className={`surface glow-card overflow-hidden ${className ?? ''}`} onMouseMove={onMove} onMouseLeave={onLeave}>
      {children}
    </div>
  )
}

function DownloadLatest({ latest, loading, error }: Props) {
  const [expanded, setExpanded] = useState<string | null>(null)
  const { ref, visible } = useInView()

  return (
    <section
      ref={ref as React.RefObject<HTMLElement>}
      id="download"
      className="mx-auto max-w-5xl scroll-mt-20 px-4 py-20"
      aria-labelledby="dl-heading"
    >
      <div className={`section-line mx-auto mb-16 w-full max-w-xs ${visible ? 'animate-line-grow' : 'scale-x-0'}`} />
      <h2
        id="dl-heading"
        className={`text-center text-[28px] font-extrabold tracking-tight ${visible ? 'animate-slide-up' : 'opacity-0'}`}
      >
        Download Songnest
      </h2>
      <p className={`mx-auto mt-3 max-w-md text-center text-[14px] text-[var(--muted-foreground)] ${visible ? 'animate-fade-up stagger-2' : 'opacity-0'}`}>
        Pick your device. That&apos;s it.
      </p>
      {loading ? (
        <div className="mt-12 grid gap-4 sm:grid-cols-2" aria-label="Loading downloads">
          {[0, 1, 2, 3].map((i) => (
            <div key={i} className="h-28 animate-pulse rounded-[16px] bg-[var(--muted)]" />
          ))}
        </div>
      ) : error || !latest ? (
        <div className="surface-static mx-auto mt-12 max-w-lg p-6 text-center" role="alert">
          <p className="text-[15px] font-bold">Couldn&apos;t load downloads right now.</p>
          <p className="mt-1.5 text-[13px] text-[var(--muted-foreground)]">
            {error ?? 'No releases found yet.'} Try GitHub directly:
          </p>
          <a
            href="https://github.com/Smasduq/songnest/releases"
            target="_blank"
            rel="noreferrer"
            className="pill-btn pill-btn-primary mt-4 px-6 py-2.5 text-[13px]"
          >
            Open GitHub releases
          </a>
        </div>
      ) : (
        <div className="perspective-container mt-12 grid gap-4 sm:grid-cols-2">
          {PLATFORMS.map((p, i) => {
            const allAssets = sortAssets(latest.assets).filter(
              (a) =>
                isDownloadableAsset(a.name) &&
                !isUpdateBundle(a.name) &&
                p.osKeys.includes(classifyAsset(a.name).os),
            )
            if (allAssets.length === 0) return null

            const recommended =
              p.key === 'android'
                ? pickAndroidAsset(latest.assets, detectAndroidAbi())
                : allAssets[0]

            const isExpanded = expanded === p.key
            const Icon = p.icon

            return (
              <TiltPlatform
                key={p.key}
                className={visible ? `animate-fade-up stagger-${Math.min(i + 1, 4)}` : 'opacity-0'}
              >
                {recommended ? (
                  <a
                    href={recommended.browser_download_url}
                    className="relative z-10 flex items-center gap-4 p-5 transition-colors hover:bg-[rgba(246,245,242,0.02)]"
                  >
                    <div className="flex size-12 shrink-0 items-center justify-center rounded-[14px] bg-[var(--muted)] ring-1 ring-[var(--border)]">
                      <Icon className="size-5 text-[var(--accent)]" aria-hidden="true" />
                    </div>
                    <div className="min-w-0 flex-1">
                      <h3 className="text-[15px] font-bold">{p.title}</h3>
                      <p className="text-[12px] text-[var(--muted-foreground)]">
                        {p.subtitle} · {latest.tag_name}
                        {recommended.size > 0 ? ` · ${formatBytes(recommended.size)}` : ''}
                      </p>
                    </div>
                    <ArrowDownToLine className="size-4 shrink-0 text-[var(--muted-foreground)]" aria-hidden="true" />
                  </a>
                ) : null}

                {allAssets.length > 1 ? (
                  <>
                    <button
                      onClick={() => setExpanded(isExpanded ? null : p.key)}
                      className="relative z-10 flex w-full items-center justify-center gap-1.5 border-t border-[var(--border)] px-4 py-2 text-[12px] font-medium text-[var(--muted-foreground)] transition-colors hover:text-[var(--foreground)]"
                    >
                      {isExpanded ? 'Hide' : 'More'} options
                      <ChevronDown
                        className={`size-3 transition-transform duration-200 ${isExpanded ? 'rotate-180' : ''}`}
                        aria-hidden="true"
                      />
                    </button>
                    {isExpanded ? (
                      <div className="relative z-10 border-t border-[var(--border)] px-4 pb-4 pt-2 animate-fade-in">
                        {p.key === 'android' ? (
                          <p className="mb-2.5 text-[11px] leading-relaxed text-[var(--muted-foreground)]">
                            The first option is matched to your phone. If it won&apos;t install, try another.
                          </p>
                        ) : null}
                        <ul className="space-y-1.5">
                          {allAssets.map((a) => (
                            <li key={a.id}>
                              <a
                                href={a.browser_download_url}
                                className="flex min-w-0 items-center justify-between gap-2 rounded-[10px] bg-[var(--muted)] px-3.5 py-2.5 text-[12px] transition-colors hover:bg-[rgba(246,245,242,0.06)]"
                              >
                                <span className="min-w-0 truncate font-medium">
                                  {friendlyName(a.name, p.key)}
                                </span>
                                <span className="flex shrink-0 items-center gap-1.5 text-[var(--muted-foreground)]">
                                  {a.size > 0 ? <span className="tabular-nums">{formatBytes(a.size)}</span> : null}
                                  <ArrowDownToLine className="size-3" aria-hidden="true" />
                                </span>
                              </a>
                            </li>
                          ))}
                        </ul>
                      </div>
                    ) : null}
                  </>
                ) : null}
              </TiltPlatform>
            )
          })}
        </div>
      )}
    </section>
  )
}

export default memo(DownloadLatest)
