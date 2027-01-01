/* Settings, laid out as on the iPhone and iPad (Shell/ShellSettings.swift): a list of pages (beside the page on a
 * tablet, on its own on a phone), "Search settings" that shows the working rows, the same groups and words. */
import { ArrowLeft, Search, X } from 'lucide-react'
import { useEffect, useState } from 'react'
import { useLocation, useNavigate, useSearchParams } from 'react-router-dom'
import { PaperPage } from '../app/paper'
import { useMedia } from '../lib/useMedia'
import { useSettings } from '../stores/settings'
import { useSettingsPages } from '../features/settings/pages'
import type { Group, Page } from '../features/settings/ui'
import '../features/settings/settings.css'

/** old links and the guide's names for the pages */
const ALIAS: Record<string, string> = { toolbar: 'bars', sidebar: 'menu', writing: 'pencil', accessibility: 'appearance', canvas: 'pencil' }

export function SettingsPage() {
  const s = useSettings()
  const nav = useNavigate()
  const location = useLocation()
  const [params] = useSearchParams()
  const wide = useMedia('(min-width: 700px)')
  const [query, setQuery] = useState('')
  const asked = params.get('section') ?? ''
  const want = ALIAS[asked] ?? asked
  // a page is its own step back (the back button goes to the list on a phone)
  const go = (id: string) => {
    setQuery('')
    nav(`/settings?section=${id}`, { replace: wide && id !== 'icons' && id !== 'storage', state: { inside: true } })
  }
  const back = (to: string) => ((location.state as { inside?: boolean } | null)?.inside ? nav(-1) : nav(to ? `/settings?section=${to}` : '/settings', { replace: true }))
  const { pages, sheets } = useSettingsPages(s, go)
  const all = pages.flatMap((p) => p[1])
  const current = all.find((p) => p.id === want) ?? (wide ? all.find((p) => p.id === 'appearance') : undefined)
  useEffect(() => {
    document.querySelector('.set-page')?.scrollTo?.(0, 0)
    window.scrollTo(0, 0)
  }, [current?.id])

  const q = query.trim().toLowerCase()
  const found: Group[] = []
  if (q)
    for (const p of all)
      for (const g of p.groups) {
        const title = p.title + (g.title ? ` · ${g.title}` : '')
        const rows = title.toLowerCase().includes(q) ? g.rows : g.rows.filter((r) => r.words.toLowerCase().includes(q))
        if (rows.length) found.push({ title, rows })
      }
  const onPage = wide || !!current || !!q
  const onList = wide || (!current && !q)

  const search = (
    <label className="set-search">
      <Search size={17} aria-hidden />
      <input type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search settings" aria-label="Search settings" />
      {query && (
        <button type="button" aria-label="Clear the search" onClick={() => setQuery('')}>
          <X size={16} />
        </button>
      )}
    </label>
  )
  const parent = current?.parent
  return (
    <PaperPage max={1100}>
      <div className={`set-all${wide ? ' set-wide' : ''}`}>
        {(onList || q) && (
          <div className="set-side">
            {onList && !(q && !wide) && <h1 className="set-title">Settings</h1>}
            {search}
            {onList && (
              <nav aria-label="Settings sections" data-testid="settings-index">
                {pages.map(([name, list]) => (
                  <div key={name ?? ''}>
                    {name && <div className="set-group-name">{name}</div>}
                    {list
                      .filter((p) => !p.parent)
                      .map((p) => (
                        <button key={p.id} type="button" className="set-item" aria-current={!q && wide && (current?.id === p.id || parent === p.id) ? 'page' : undefined} onClick={() => go(p.id)} data-testid={`settings-${p.id}`}>
                          <Tile page={p} />
                          <span className="set-text">
                            <span className="set-label">{p.title}</span>
                            <span className="set-sub set-one">{p.status}</span>
                          </span>
                        </button>
                      ))}
                  </div>
                ))}
              </nav>
            )}
          </div>
        )}
        {onPage && (
          <div className="set-page" data-testid="settings-page">
            <header className="set-head">
              {!q && current && (parent || !wide) && (
                <button type="button" className="set-back" aria-label="Back" onClick={() => back(parent ?? '')}>
                  <ArrowLeft size={20} />
                </button>
              )}
              <div>
                <h2>{q ? 'Results' : current?.title}</h2>
                <p>{q ? (found.length ? `For “${query.trim()}”` : '') : current?.hint}</p>
              </div>
            </header>
            {q && !found.length && <p className="set-empty">No setting called “{query.trim()}”</p>}
            {(q ? found : (current?.groups ?? [])).map((g, i) =>
              g.rows.length ? (
                <section key={g.title ?? i} className="set-group">
                  {g.title && <h3>{g.title}</h3>}
                  <div className="set-box">
                    {g.rows.map((r) => (
                      <div key={r.key}>{r.el}</div>
                    ))}
                  </div>
                  {g.footer && !q && <p className="set-foot">{g.footer}</p>}
                </section>
              ) : null,
            )}
          </div>
        )}
      </div>
      {sheets}
    </PaperPage>
  )
}

const Tile = ({ page }: { page: Page }) => (
  <span className="set-tile" style={{ background: page.tint }}>
    {page.icon}
  </span>
)
