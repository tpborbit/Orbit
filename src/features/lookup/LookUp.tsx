import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { BookOpen, ExternalLink, Globe, Languages, Volume2 } from 'lucide-react'
import { GlassButton, GlassDialog } from '../../components/glass'

/* Look Up: dictionary + Wikipedia summary + web search / translate, for selected text.
   (iPad's own Look Up can't be opened from a web page, so Samut provides its own.) */

const useLookUp = create<{ term: string | null; open: (t: string) => void; close: () => void }>((set) => ({
  term: null,
  open: (term) => set({ term: term.trim().replace(/\s+/g, ' ').slice(0, 300) }),
  close: () => set({ term: null }),
}))

export const openLookUp = (term: string) => useLookUp.getState().open(term)

const isThai = (s: string) => /[฀-๿]/.test(s)
/** single words / short phrases get a dictionary lookup */
const dictionaryWord = (s: string) => {
  const w = s.replace(/^[^\p{L}]+|[^\p{L}]+$/gu, '')
  if (isThai(w)) return w.length <= 30 && !/\s/.test(w) ? w : null
  return /^[A-Za-z][A-Za-z'’-]*( [A-Za-z][A-Za-z'’-]*){0,2}$/.test(w) ? w.toLowerCase() : null
}

interface DictEntry {
  word: string
  phonetic?: string
  audio?: string
  meanings: Array<{ pos: string; defs: Array<{ d: string; ex?: string }>; synonyms: string[] }>
}
interface WikiSummary {
  title: string
  extract: string
  url: string
  thumb?: string
}

// Wikimedia asks browser apps to identify themselves with this header.
const WM_HEADERS = { 'Api-User-Agent': 'Samut/1.0 (study planner app)' }

async function getJson<T>(url: string, headers?: Record<string, string>): Promise<T | null> {
  const ctrl = new AbortController()
  const t = setTimeout(() => ctrl.abort(), 7000)
  try {
    const r = await fetch(url, { signal: ctrl.signal, headers })
    if (!r.ok) return null
    return (await r.json()) as T
  } catch {
    return null
  } finally {
    clearTimeout(t)
  }
}

/** Wiktionary returns small HTML snippets; keep the text only. */
const plain = (html: string) => new DOMParser().parseFromString(html, 'text/html').body.textContent?.replace(/\s+/g, ' ').trim() ?? ''

/** Definitions from Wiktionary (Wikimedia) — English and Thai words, among others. */
async function lookupDictionary(word: string): Promise<DictEntry | null> {
  type Def = { definition: string; examples?: string[]; parsedExamples?: Array<{ example: string }> }
  type Api = Record<string, Array<{ partOfSpeech: string; language: string; definitions: Def[] }>>
  const j = await getJson<Api>(`https://en.wiktionary.org/api/rest_v1/page/definition/${encodeURIComponent(word)}?redirect=true`, WM_HEADERS)
  if (!j) return null
  const lang = isThai(word) ? 'th' : 'en'
  const entries = j[lang] ?? Object.values(j)[0]
  if (!entries?.length) return null
  const meanings = entries
    .slice(0, 4)
    .map((m) => ({
      pos: m.partOfSpeech.toLowerCase(),
      defs: m.definitions
        .map((d) => ({ d: plain(d.definition), ex: d.parsedExamples?.[0]?.example ? plain(d.parsedExamples[0].example) : d.examples?.[0] ? plain(d.examples[0]) : undefined }))
        .filter((d) => d.d)
        .slice(0, 3),
      synonyms: [] as string[],
    }))
    .filter((m) => m.defs.length)
  return meanings.length ? { word, meanings } : null
}

async function lookupWikipedia(term: string): Promise<WikiSummary | null> {
  const lang = isThai(term) ? 'th' : 'en'
  type Api = { type?: string; title: string; extract?: string; content_urls?: { mobile?: { page?: string }; desktop?: { page?: string } }; thumbnail?: { source: string } }
  const j = await getJson<Api>(`https://${lang}.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(term.replace(/ /g, '_'))}?redirect=true`, WM_HEADERS)
  if (!j || !j.extract || j.type === 'disambiguation') return null
  return { title: j.title, extract: j.extract, url: j.content_urls?.mobile?.page ?? j.content_urls?.desktop?.page ?? `https://${lang}.wikipedia.org/wiki/${encodeURIComponent(term)}`, thumb: j.thumbnail?.source }
}

export function LookUpHost() {
  const term = useLookUp((s) => s.term)
  const close = useLookUp((s) => s.close)
  const [dict, setDict] = useState<DictEntry | null | 'loading'>(null)
  const [wiki, setWiki] = useState<WikiSummary | null | 'loading'>(null)

  useEffect(() => {
    if (!term) return
    let alive = true
    const word = dictionaryWord(term)
    setDict(word ? 'loading' : null)
    setWiki('loading')
    if (word) void lookupDictionary(word).then((d) => alive && setDict(d))
    void lookupWikipedia(term).then((w) => alive && setWiki(w))
    return () => {
      alive = false
    }
  }, [term])

  if (!term) return null
  const offline = typeof navigator !== 'undefined' && !navigator.onLine
  const toLang = isThai(term) ? 'en' : 'th'
  const links = [
    { label: 'Search the web', icon: <Globe size={16} />, href: `https://www.google.com/search?q=${encodeURIComponent(term)}` },
    { label: toLang === 'th' ? 'Translate to Thai' : 'Translate to English', icon: <Languages size={16} />, href: `https://translate.google.com/?sl=auto&tl=${toLang}&text=${encodeURIComponent(term)}&op=translate` },
  ]
  const nothing = dict !== 'loading' && wiki !== 'loading' && !dict && !wiki

  return (
    <GlassDialog open onClose={close} title="Look Up" width={520}>
      <div data-testid="lookup">
        <div className="mb-3 text-[22px] leading-tight font-semibold break-words">{term.length > 120 ? term.slice(0, 120) + '…' : term}</div>

        {offline && <p className="mb-3 rounded-[12px] bg-[var(--hover)] p-3 text-[13px] text-[var(--text-2)]">You’re offline — definitions need an internet connection.</p>}

        {dict === 'loading' && <div className="mb-3 h-16 animate-pulse rounded-[12px] bg-[var(--hover)]" />}
        {dict && dict !== 'loading' && (
          <section className="mb-4" data-testid="lookup-dictionary">
            <div className="mb-1 flex items-center gap-2 text-[12px] font-semibold tracking-wide text-[var(--text-2)] uppercase">
              <BookOpen size={14} /> Dictionary
            </div>
            <div className="flex items-center gap-2">
              <span className="text-[17px] font-semibold">{dict.word}</span>
              {dict.phonetic && <span className="text-[15px] text-[var(--text-2)]">{dict.phonetic}</span>}
              {dict.audio && (
                <GlassButton
                  iconOnly
                  size="sm"
                  aria-label="Pronounce"
                  icon={<Volume2 size={16} />}
                  onClick={() => {
                    try {
                      void new Audio(dict.audio).play()
                    } catch {
                      /* ignore */
                    }
                  }}
                />
              )}
            </div>
            {dict.meanings.map((m, i) => (
              <div key={i} className="mt-2">
                <div className="text-[13px] font-semibold text-[var(--accent-text)] italic">{m.pos}</div>
                <ol className="ml-5 list-decimal text-[14px] leading-snug">
                  {m.defs.map((d, k) => (
                    <li key={k} className="mt-1">
                      {d.d}
                      {d.ex && <div className="text-[13px] text-[var(--text-2)] italic">“{d.ex}”</div>}
                    </li>
                  ))}
                </ol>
                {m.synonyms.length > 0 && <div className="mt-1 text-[12px] text-[var(--text-2)]">Similar: {m.synonyms.join(', ')}</div>}
              </div>
            ))}
          </section>
        )}

        {wiki === 'loading' && <div className="mb-3 h-20 animate-pulse rounded-[12px] bg-[var(--hover)]" />}
        {wiki && wiki !== 'loading' && (
          <section className="mb-4" data-testid="lookup-wikipedia">
            <div className="mb-1 flex items-center gap-2 text-[12px] font-semibold tracking-wide text-[var(--text-2)] uppercase">
              <Globe size={14} /> Wikipedia
            </div>
            <div className="flex gap-3">
              {wiki.thumb && <img src={wiki.thumb} alt="" className="h-20 w-20 shrink-0 rounded-[10px] object-cover" />}
              <div className="min-w-0">
                <div className="text-[15px] font-semibold">{wiki.title}</div>
                <p className="line-clamp-6 text-[14px] leading-snug">{wiki.extract}</p>
                <a href={wiki.url} target="_blank" rel="noopener noreferrer" className="mt-1 inline-flex items-center gap-1 text-[13px] font-medium text-[var(--accent-text)]">
                  Read on Wikipedia <ExternalLink size={12} />
                </a>
              </div>
            </div>
          </section>
        )}

        {nothing && !offline && <p className="mb-4 text-[14px] text-[var(--text-2)]">No dictionary or encyclopedia entry found. Try a web search.</p>}

        <div className="flex flex-wrap gap-2">
          {links.map((l) => (
            <a key={l.label} href={l.href} target="_blank" rel="noopener noreferrer" className="glass glass-control inline-flex h-10 items-center gap-2 rounded-[12px] px-3 text-[14px] font-medium">
              {l.icon}
              {l.label}
            </a>
          ))}
        </div>
        <p className="mt-3 text-[11px] text-[var(--text-3)]">Definitions: Wiktionary · Summaries: Wikipedia. Looked-up text is sent to these services.</p>
      </div>
    </GlassDialog>
  )
}
