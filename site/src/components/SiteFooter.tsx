import { memo } from 'react'
import { REPO_URL, WHATSAPP_URL } from '../lib/releases.ts'

function SiteFooter() {
  return (
    <footer className="border-t border-[var(--border)]">
      <div className="mx-auto flex max-w-5xl flex-col gap-4 px-4 py-10 text-[12px] text-[var(--muted-foreground)] md:flex-row md:flex-wrap md:items-center md:justify-between">
        <p className="font-bold text-[var(--accent)]">Songnest — music player and library. MIT / Apache-2.0.</p>
        <nav className="flex flex-wrap gap-4" aria-label="Footer">
          <a className="transition-colors hover:text-[var(--foreground)]" href={WHATSAPP_URL} target="_blank" rel="noreferrer">
            WhatsApp community
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href={REPO_URL} target="_blank" rel="noreferrer">
            GitHub
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href={`${REPO_URL}/releases`} target="_blank" rel="noreferrer">
            Releases
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#analytics">
            Analytics
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#privacy">
            Privacy
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="#terms">
            Terms
          </a>
        </nav>
        <nav className="flex flex-wrap gap-4" aria-label="Other projects by Smasduq">
          <a className="transition-colors hover:text-[var(--foreground)]" href="https://smasduq.xyz">
            Smasduq.xyz
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="https://link.smasduq.xyz">
            LinkBio
          </a>
          <a className="transition-colors hover:text-[var(--foreground)]" href="https://ani-pull.smasduq.xyz">
            Ani-pull
          </a>
        </nav>
      </div>
    </footer>
  )
}

export default memo(SiteFooter)
