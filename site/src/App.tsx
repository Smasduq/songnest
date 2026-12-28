import { Suspense, lazy, useEffect, useMemo, useState } from 'react'
import SiteHeader from './components/SiteHeader.tsx'
import Hero from './components/Hero.tsx'
import Features from './components/Features.tsx'
import HowItWorks from './components/HowItWorks.tsx'
import DownloadLatest from './components/DownloadLatest.tsx'
import PackageManagers from './components/PackageManagers.tsx'
import Faq from './components/Faq.tsx'
import SiteFooter from './components/SiteFooter.tsx'
import Particles from './components/Particles.tsx'
import Privacy from './pages/Privacy.tsx'
import Terms from './pages/Terms.tsx'
import Analytics from './pages/Analytics.tsx'
import { fetchReleases, type Release } from './lib/releases.ts'

const ReleaseList = lazy(() => import('./components/ReleaseList.tsx'))

type SitePage = 'home' | 'privacy' | 'terms' | 'analytics'

function pageFromHash(): SitePage {
  if (typeof window === 'undefined') return 'home'
  const hash = window.location.hash.replace(/^#/, '').split('?')[0]
  if (hash === 'privacy') return 'privacy'
  if (hash === 'terms') return 'terms'
  if (hash === 'analytics') return 'analytics'
  return 'home'
}

export default function App() {
  const [releases, setReleases] = useState<Release[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [page, setPage] = useState<SitePage>(() => pageFromHash())

  useEffect(() => {
    const onHashChange = () => {
      setPage(pageFromHash())
      window.scrollTo(0, 0)
    }
    window.addEventListener('hashchange', onHashChange)
    return () => window.removeEventListener('hashchange', onHashChange)
  }, [])

  useEffect(() => {
    const controller = new AbortController()
    let mounted = true
    fetchReleases(controller.signal)
      .then((data) => {
        if (mounted) {
          setReleases(data)
          setLoading(false)
        }
      })
      .catch((err: unknown) => {
        if (mounted && !controller.signal.aborted) {
          setError(err instanceof Error ? err.message : 'Failed to load releases')
          setLoading(false)
        }
      })
    return () => {
      mounted = false
      controller.abort()
    }
  }, [])

  const latest = useMemo(() => releases.find((r) => !r.prerelease) ?? releases[0] ?? null, [releases])

  if (page !== 'home') {
    return (
      <div id="top" className="min-h-dvh bg-[var(--background)] text-[var(--foreground)]">
        <div className="aurora" aria-hidden="true" />
        <Particles />
        <SiteHeader />
        <main>
          {page === 'privacy' ? (
            <Privacy />
          ) : page === 'terms' ? (
            <Terms />
          ) : (
            <Analytics releases={releases} loading={loading} error={error} />
          )}
        </main>
        <SiteFooter />
      </div>
    )
  }

  return (
    <div id="top" className="min-h-dvh bg-[var(--background)] text-[var(--foreground)]">
      <div className="aurora" aria-hidden="true" />
      <Particles />
      <SiteHeader />
      <main>
        <Hero latest={latest} loading={loading} error={error} releases={releases} />
        <Features />
        <HowItWorks />
        <DownloadLatest latest={latest} loading={loading} error={error} />
        <PackageManagers />
        <Suspense
          fallback={
            <div className="mx-auto max-w-5xl px-4 py-10" aria-label="Loading releases section">
              <div className="h-40 animate-pulse rounded-[16px] bg-[var(--muted)]" />
            </div>
          }
        >
          <ReleaseList releases={releases} loading={loading} error={error} />
        </Suspense>
        <Faq />
      </main>
      <SiteFooter />
    </div>
  )
}
