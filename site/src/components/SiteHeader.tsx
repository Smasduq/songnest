import { REPO_URL } from '../lib/releases.ts'

export default function SiteHeader() {
  return (
    <header className="frosted-header sticky top-0 z-40">
      <div className="mx-auto flex h-14 max-w-5xl items-center justify-between px-4">
        <a href="#top" className="flex items-center gap-2.5" aria-label="Songnest home">
          <img
            src="/songnest-logo.png"
            alt=""
            width={30}
            height={30}
            className="size-[30px] rounded-[8px] object-cover"
          />
          <span className="text-[16px] font-extrabold tracking-[-0.5px]">Songnest</span>
        </a>
        <nav className="hidden items-center gap-5 text-[13px] font-medium text-[var(--muted-foreground)] md:flex" aria-label="Primary">
          <a className="transition-colors hover:text-[var(--foreground)]" href="#features">Features</a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#how-it-works">How it works</a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#download">Download</a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#faq">FAQ</a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#analytics">Analytics</a>
        </nav>
        <div className="flex shrink-0 items-center gap-2">
          <a
            href={REPO_URL}
            target="_blank"
            rel="noreferrer"
            className="pill-btn pill-btn-ghost hidden px-4 py-1.5 text-[13px] sm:inline-flex"
          >
            GitHub
          </a>
          <a href="#download" className="pill-btn pill-btn-primary px-5 py-1.5 text-[13px]">
            Download
          </a>
        </div>
      </div>
    </header>
  )
}
