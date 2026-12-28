import { memo, useMemo, useState } from 'react'
import { ArrowDownToLine, ArrowUpRight } from 'lucide-react'
import {
  classifyAsset,
  formatBytes,
  formatDate,
  isDownloadableAsset,
  sortAssets,
  type OsKey,
  type Release,
} from '../lib/releases.ts'

interface Props {
  releases: Release[]
  loading: boolean
  error: string | null
}

const FILTERS: { key: OsKey | 'all'; label: string }[] = [
  { key: 'all', label: 'All' },
  { key: 'windows', label: 'Windows' },
  { key: 'linux', label: 'Linux' },
  { key: 'macos-arm64', label: 'macOS Arm' },
  { key: 'macos-x64', label: 'macOS Intel' },
  { key: 'android', label: 'Android' },
]

function ReleaseCard({ release, filter }: { release: Release; filter: OsKey | 'all' }) {
  const [expanded, setExpanded] = useState(false)
  const assets = useMemo(() => {
    const sorted = sortAssets(release.assets.filter((a) => isDownloadableAsset(a.name)))
    if (filter === 'all') return sorted
    return sorted.filter((a) => {
      const os = classifyAsset(a.name).os
      if (filter === 'macos-arm64') return os === 'macos-arm64' || os === 'macos'
      if (filter === 'macos-x64') return os === 'macos-x64' || os === 'macos'
      return os === filter
    })
  }, [release.assets, filter])

  const totalDownloads = release.assets
    .filter((a) => isDownloadableAsset(a.name))
    .reduce((sum, a) => sum + a.download_count, 0)

  return (
    <article className="surface-static p-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="text-[15px] font-bold tabular-nums">{release.tag_name}</h3>
        {release.prerelease ? (
          <span className="rounded-full border border-[var(--border)] px-2 py-0.5 text-[10px] font-medium text-[var(--muted-foreground)]">
            pre-release
          </span>
        ) : (
          <span className="rounded-full bg-[var(--foreground)] px-2 py-0.5 text-[10px] font-bold text-[var(--background)]">
            stable
          </span>
        )}
        <span className="text-[12px] text-[var(--muted-foreground)]">
          {formatDate(release.published_at)}
          {totalDownloads > 0 ? ` · ${totalDownloads.toLocaleString()} downloads` : ''}
        </span>
        <a
          href={release.html_url}
          target="_blank"
          rel="noreferrer"
          aria-label={`View ${release.tag_name} on GitHub`}
          className="ml-auto inline-flex items-center gap-1 text-[12px] text-[var(--muted-foreground)] transition-colors hover:text-[var(--foreground)]"
        >
          Notes <ArrowUpRight className="size-3.5" aria-hidden="true" />
        </a>
      </div>
      {release.body ? (
        <div className="mt-2">
          <p
            className={`text-[12px] leading-relaxed whitespace-pre-line wrap-anywhere text-[var(--muted-foreground)] ${expanded ? '' : 'line-clamp-3'}`}
          >
            {release.body.slice(0, 1200)}
          </p>
          {release.body.length > 220 ? (
            <button
              type="button"
              onClick={() => setExpanded((v) => !v)}
              className="mt-1 text-[12px] font-medium text-[var(--accent)] underline underline-offset-4"
            >
              {expanded ? 'Show less' : 'Show more'}
            </button>
          ) : null}
        </div>
      ) : null}
      {assets.length === 0 ? (
        <p className="mt-3 text-[12px] text-[var(--muted-foreground)]">No files for this filter.</p>
      ) : (
        <ul className="mt-3 grid gap-1.5 sm:grid-cols-2">
          {assets.map((a) => {
            const { label } = classifyAsset(a.name)
            return (
              <li key={a.id} className="min-w-0">
                <a
                  href={a.browser_download_url}
                  className="flex min-w-0 items-center justify-between gap-2 rounded-[10px] bg-[var(--muted)] px-3 py-2 text-[12px] transition-colors hover:bg-[rgba(246,245,242,0.06)]"
                >
                  <span className="min-w-0">
                    <span className="block truncate font-medium" title={a.name}>
                      {a.name}
                    </span>
                    <span className="block text-[10px] text-[var(--muted-foreground)]">
                      {label}
                      {a.size > 0 ? ` · ${formatBytes(a.size)}` : ''}
                      {a.download_count > 0 ? ` · ${a.download_count.toLocaleString()}` : ''}
                    </span>
                  </span>
                  <ArrowDownToLine className="size-3.5 shrink-0 text-[var(--muted-foreground)]" aria-hidden="true" />
                </a>
              </li>
            )
          })}
        </ul>
      )}
    </article>
  )
}

const MemoCard = memo(ReleaseCard)

function ReleaseList({ releases, loading, error }: Props) {
  const [filter, setFilter] = useState<OsKey | 'all'>('all')
  const [showStableOnly, setShowStableOnly] = useState(true)

  const visible = useMemo(
    () => (showStableOnly ? releases.filter((r) => !r.prerelease) : releases),
    [releases, showStableOnly],
  )

  return (
    <section id="releases" className="mx-auto max-w-5xl scroll-mt-20 px-4 py-16" aria-labelledby="releases-heading">
      <h2 id="releases-heading" className="text-center text-[26px] font-extrabold tracking-tight">
        All releases
      </h2>
      <p className="mx-auto mt-2 max-w-md text-center text-[14px] text-[var(--muted-foreground)]">
        Every version, straight from GitHub.
      </p>
      <div className="mt-6 flex flex-wrap items-center justify-center gap-2" role="group" aria-label="Filter by system">
        {FILTERS.map((f) => (
          <button
            key={f.key}
            type="button"
            onClick={() => setFilter(f.key)}
            aria-pressed={filter === f.key}
            className={`rounded-full px-3.5 py-1.5 text-[12px] font-medium transition-all ${
              filter === f.key
                ? 'bg-[var(--foreground)] text-[var(--background)] font-bold'
                : 'bg-[var(--muted)] text-[var(--muted-foreground)] border border-[var(--border)] hover:text-[var(--foreground)]'
            }`}
          >
            {f.label}
          </button>
        ))}
        <label className="ml-1 inline-flex cursor-pointer items-center gap-2 text-[12px] text-[var(--muted-foreground)]">
          <input
            type="checkbox"
            checked={showStableOnly}
            onChange={(e) => setShowStableOnly(e.target.checked)}
            className="size-3.5 accent-[var(--foreground)]"
          />
          Stable only
        </label>
      </div>
      {loading ? (
        <div className="mt-6 space-y-3" aria-label="Loading releases">
          {[0, 1].map((i) => (
            <div key={i} className="h-40 animate-pulse rounded-[16px] bg-[var(--muted)]" />
          ))}
        </div>
      ) : error ? (
        <div className="surface-static mt-6 p-5" role="alert">
          <p className="text-[14px] font-bold">Couldn&apos;t load the release list.</p>
          <p className="mt-1 text-[12px] text-[var(--muted-foreground)]">{error}</p>
        </div>
      ) : visible.length === 0 ? (
        <p className="surface-static mt-6 p-5 text-center text-[12px] text-[var(--muted-foreground)]">
          No releases match this filter yet.
        </p>
      ) : (
        <div className="mt-6 space-y-3">
          {visible.map((r) => (
            <MemoCard key={r.id} release={r} filter={filter} />
          ))}
        </div>
      )}
    </section>
  )
}

export default memo(ReleaseList)
