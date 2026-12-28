import { memo, useState } from 'react'
import { ChevronDown, Terminal } from 'lucide-react'

const MANAGERS: { title: string; hint: string; commands: string[] }[] = [
  {
    title: 'Debian / Ubuntu',
    hint: 'apt repo',
    commands: [
      'echo "deb [trusted=yes] https://raw.githubusercontent.com/Smasduq/songnest/pkg stable main" | sudo tee /etc/apt/sources.list.d/songnest.list',
      'sudo apt update && sudo apt install songnest',
    ],
  },
  {
    title: 'Fedora / RHEL',
    hint: 'dnf repo',
    commands: [
      'sudo dnf config-manager --add-repo https://raw.githubusercontent.com/Smasduq/songnest/pkg/songnest.repo',
      'sudo dnf install songnest',
    ],
  },
  {
    title: 'Rust',
    hint: 'crates.io',
    commands: ['cargo install songnest'],
  },
]

function PackageManagers() {
  const [open, setOpen] = useState(false)

  return (
    <section id="install" className="mx-auto max-w-5xl scroll-mt-20 px-4 py-6" aria-labelledby="pm-heading">
      <button
        onClick={() => setOpen(!open)}
        className="surface-static flex w-full items-center justify-between px-5 py-4 text-left transition-colors hover:bg-[var(--muted)]/40"
      >
        <div className="flex items-center gap-3">
          <Terminal className="size-[18px] text-[var(--accent)]" aria-hidden="true" />
          <div>
            <h2 id="pm-heading" className="text-[14px] font-bold">
              For developers
            </h2>
            <p className="text-[12px] text-[var(--muted-foreground)]">Install via package manager or terminal</p>
          </div>
        </div>
        <ChevronDown
          className={`size-4 text-[var(--muted-foreground)] transition-transform duration-200 ${open ? 'rotate-180' : ''}`}
          aria-hidden="true"
        />
      </button>
      {open ? (
        <div className="mt-3 grid gap-3 animate-fade-in md:grid-cols-2">
          {MANAGERS.map((m) => (
            <article key={m.title} className="surface-static p-4">
              <h3 className="text-[14px] font-bold">{m.title}</h3>
              <p className="mt-0.5 text-[11px] text-[var(--muted-foreground)]">{m.hint}</p>
              <div className="mt-2.5 space-y-1.5">
                {m.commands.map((c) => (
                  <pre
                    key={c}
                    className="min-w-0 rounded-[10px] bg-[var(--muted)] p-2.5 text-[12px] leading-relaxed text-[var(--accent)] tabular-nums whitespace-pre-wrap wrap-anywhere"
                  >
                    <code>{c}</code>
                  </pre>
                ))}
              </div>
            </article>
          ))}
        </div>
      ) : null}
    </section>
  )
}

export default memo(PackageManagers)
