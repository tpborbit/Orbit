// Anki decks in and out, and cards from text files (docs/flashcards.md).
import 'fake-indexeddb/auto'
import { describe, expect, it } from 'vitest'
import initSqlJs from 'sql.js'
import { zipSync } from 'fflate'
import { db } from '../../db/db'
import { readAnkiPackage, exportAnkiDeck, htmlToText, renderCloze } from './anki'
import { parseCardsText, previewCardsFile, confirmCardsImport, deckAsText, makeDeckFromLines } from './importFile'

const SCHEMA = `
CREATE TABLE col (id integer primary key, crt integer not null, mod integer not null, scm integer not null, ver integer not null, dty integer not null, usn integer not null, ls integer not null, conf text not null, models text not null, decks text not null, dconf text not null, tags text not null);
CREATE TABLE notes (id integer primary key, guid text not null, mid integer not null, mod integer not null, usn integer not null, tags text not null, flds text not null, sfld integer not null, csum integer not null, flags integer not null, data text not null);
CREATE TABLE cards (id integer primary key, nid integer not null, did integer not null, ord integer not null, mod integer not null, usn integer not null, type integer not null, queue integer not null, due integer not null, ivl integer not null, factor integer not null, reps integer not null, lapses integer not null, left integer not null, odue integer not null, odid integer not null, flags integer not null, data text not null);
`

/** a small legacy (anki2) package: Basic, Basic+reversed, Cloze, a sub-deck, a picture, a learnt card */
async function makeApkg(): Promise<Uint8Array> {
  const SQL = await initSqlJs()
  const d = new SQL.Database()
  d.run(SCHEMA)
  const crt = Math.floor(Date.UTC(2026, 11, 1) / 1000)
  const models = {
    1: { name: 'Basic', type: 0, flds: [{ name: 'Front', ord: 0 }, { name: 'Back', ord: 1 }], tmpls: [{ ord: 0, qfmt: '{{Front}}', afmt: '{{FrontSide}}<hr id=answer>{{Back}}' }] },
    2: {
      name: 'Basic (and reversed card)',
      type: 0,
      flds: [{ name: 'Front', ord: 0 }, { name: 'Back', ord: 1 }],
      tmpls: [
        { ord: 0, qfmt: '{{Front}}', afmt: '{{FrontSide}}<hr id=answer>{{Back}}' },
        { ord: 1, qfmt: '{{Back}}', afmt: '{{FrontSide}}<hr id=answer>{{Front}}' },
      ],
    },
    3: { name: 'Cloze', type: 1, flds: [{ name: 'Text', ord: 0 }, { name: 'Extra', ord: 1 }], tmpls: [{ ord: 0, qfmt: '{{cloze:Text}}', afmt: '{{cloze:Text}}<br>{{Extra}}' }] },
  }
  const decks = { 1: { name: 'Default' }, 10: { name: 'Pharm::ANS' }, 11: { name: 'Pharm::Autacoids' } }
  d.run('insert into col values (1, ?, 0, 0, 11, 0, 0, 0, ?, ?, ?, ?, ?)', [crt, '{}', JSON.stringify(models), JSON.stringify(decks), '{}', '{}'])
  const note = (id: number, mid: number, flds: string[]) => d.run('insert into notes values (?, ?, ?, 0, 0, "", ?, ?, 0, 0, "")', [id, `g${id}`, mid, flds.join('\x1f'), flds[0]])
  const card = (id: number, nid: number, did: number, ord: number, type = 0, ivl = 0, due = id, factor = 0, reps = 0) =>
    d.run('insert into cards values (?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, 0, 0, 0, 0, 0, "")', [id, nid, did, ord, type, type === 2 ? 2 : 0, due, ivl, factor, reps])
  note(100, 1, ['Atropine', 'muscarinic <b>antagonist</b>'])
  card(1000, 100, 10, 0)
  note(101, 1, ['Histamine is stored in <img src="mast.png">', 'mast cells'])
  card(1001, 101, 11, 0, 2, 12, 40, 2600, 5) // learnt: due day 40 after crt
  note(102, 2, ['ACh', 'acetylcholine'])
  card(1002, 102, 10, 0)
  card(1003, 102, 10, 1)
  note(103, 3, ['{{c1::Epinephrine}} acts on {{c2::α and β}} receptors', 'sympathomimetic'])
  card(1004, 103, 10, 0)
  card(1005, 103, 10, 1)
  const col = d.export()
  d.close()
  return zipSync({ 'collection.anki2': col, media: new TextEncoder().encode(JSON.stringify({ 0: 'mast.png' })), 0: new Uint8Array([137, 80, 78, 71, 1, 2, 3]) })
}

/** a newest-kind collection (schema 18) as Anki writes it: names in its own "unicase" order, a cloze and a covered picture */
async function newestCollection(): Promise<Uint8Array> {
  const SQL = await initSqlJs()
  const d = new SQL.Database()
  const text = (no: number, s: string) => { const b = new TextEncoder().encode(s); return [no * 8 + 2, ...(b.length > 127 ? [(b.length & 127) | 128, b.length >> 7] : [b.length]), ...b] }
  d.run(SCHEMA)
  d.run(`CREATE TABLE fields (ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE BINARY , config blob NOT NULL, PRIMARY KEY (ntid, ord)) without rowid;
CREATE UNIQUE INDEX idx_fields_name_ntid ON fields (name, ntid);
CREATE TABLE templates (ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE BINARY , mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL, PRIMARY KEY (ntid, ord)) without rowid;
CREATE TABLE notetypes (id integer NOT NULL PRIMARY KEY, name text NOT NULL COLLATE BINARY , mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL);
CREATE UNIQUE INDEX idx_notetypes_name ON notetypes (name);
CREATE TABLE decks (id integer PRIMARY KEY NOT NULL, name text NOT NULL COLLATE BINARY , mtime_secs integer NOT NULL, usn integer NOT NULL, common blob NOT NULL, kind blob NOT NULL);
CREATE UNIQUE INDEX idx_decks_name ON decks (name);`)
  d.run("insert into col values (1, 1764547200, 0, 0, 18, 0, 0, 0, '', '', '', '', '')")
  const type = (id: number, name: string, cloze: boolean, fields: string[], q: string, a: string) => {
    d.run('insert into notetypes values (?, ?, 0, 0, ?)', [id, name, new Uint8Array(cloze ? [8, 1] : [])])
    fields.forEach((f, i) => d.run("insert into fields values (?, ?, ?, x'')", [id, i, f]))
    d.run('insert into templates values (?, 0, ?, 0, 0, ?)', [id, name, new Uint8Array([...text(1, q), ...text(2, a)])])
  }
  type(1, 'Basic', false, ['Front', 'Back'], '{{Front}}', '{{FrontSide}}<hr id=answer>{{Back}}')
  type(2, 'Image Occlusion', true, ['Occlusion', 'Image', 'Header', 'Back Extra'], '<div style="display: none">{{cloze:Occlusion}}</div>{{Image}}', '{{cloze:Occlusion}}{{Image}}')
  d.run("insert into decks values (1, 'Default', 0, 0, x'', x''), (5, 'Lecture 14', 0, 0, x'', x'')")
  const note = (id: number, mid: number, flds: string[], ords: number[]) => {
    d.run('insert into notes values (?, ?, ?, 0, 0, "", ?, ?, 0, 0, "")', [id, `g${id}`, mid, flds.join('\x1f'), flds[0]])
    ords.forEach((o) => d.run('insert into cards values (?, ?, 5, ?, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "")', [id * 10 + o, id, o]))
  }
  note(1, 1, ['Autacoids?', 'Local mediators'], [0])
  note(2, 2, ['{{c1::image-occlusion:rect:left=.1:top=.2:width=.3:height=.1:oi=1}}<br>{{c2::image-occlusion:ellipse:left=.5:top=.5:rx=.1:ry=.05}}<br>{{c3::image-occlusion:polygon:points=.7,.1 .9,.1 .8,.3}}', '<img src="heart.jpg">', '', 'Left atrium'], [0, 1, 2])
  const b = d.export()
  d.close()
  // (SQLite here doesn't know "unicase", so it can't write it: the same length, put in afterwards)
  const s = 'COLLATE BINARY '
  for (let i = 0; i < b.length - s.length; i++) if (s.split('').every((c, k) => b[i + k] === c.charCodeAt(0))) b.set([...'COLLATE unicase'].map((c) => c.charCodeAt(0)), i)
  return b
}

describe('Anki import', () => {
  it('a deck from the newest Anki: its own name order, and pictures with covered parts', async () => {
    const pkg = await readAnkiPackage(zipSync({ 'collection.anki21': await newestCollection(), media: new TextEncoder().encode('{"0":"heart.jpg"}'), 0: new Uint8Array([255, 216, 255]) }), 'x.apkg')
    expect(pkg.decks).toEqual([{ name: 'Lecture 14', count: 4 }])
    expect(pkg.cards[0]).toMatchObject({ front: 'Autacoids?', back: 'Local mediators' })
    const covered = pkg.cards.slice(1)
    expect(covered.map((c) => c.cover?.at)).toEqual([0, 1, 2])
    expect(covered[0]).toMatchObject({ front: 'What’s covered here?', back: 'Left atrium', frontImages: ['heart.jpg'] })
    expect(covered[0].cover?.boxes).toEqual([[0.1, 0.2, 0.3, 0.1], [0.5, 0.5, 0.2, 0.1], [0.7, 0.1, 0.2, 0.2]])
  })

  it('a zip of decks and lists: each its own deck; a zip without any says what’s in it', async () => {
    const enc = (s: string) => new TextEncoder().encode(s)
    const zip = (o: Record<string, Uint8Array>, name = 'Cards.zip') => new File([zipSync(o) as BlobPart], name)
    const p = await previewCardsFile(zip({ 'Set/ANS.apkg': await makeApkg(), 'Set/Words.csv': enc('Dog,หมา\nCat,แมว'), '__MACOSX/Set/._Words.csv': enc('x'), 'Set/notes.docx': enc('x') }))
    expect(p).toMatchObject({ kind: 'anki', total: 8 })
    expect(p.decks.map((d) => d.name)).toContain('Words')
    const seen: number[] = []
    const r = await confirmCardsImport(p.importId, { keepProgress: true }, (d) => seen.push(d))
    expect(r.added).toBe(8)
    expect(seen.at(-1)).toBeLessThanOrEqual(8)
    expect(await db.cards.where('deck').equals('Words').count()).toBe(2)
    // a deck that was renamed to .zip on the way
    expect((await previewCardsFile(zip({ 'collection.anki2': new Uint8Array([1]) }))).error).not.toMatch(/No flashcards/)
    expect((await previewCardsFile(zip({ 'a/Lecture.docx': enc('x') }))).error).toBe('No flashcards in this zip (it holds Lecture.docx)')
    await db.cards.clear()
  })

  it('picture names with spaces, a % or & come through (one of them stopped the whole deck)', () => {
    const f = (h: string) => htmlToText(h).images
    expect(f('<img src="50% dextrose.png">')).toEqual(['50% dextrose.png'])
    expect(f('<img alt="x" src="beta blocker 1.jpg" class="a">')).toEqual(['beta blocker 1.jpg'])
    expect(f("<img src='a%20b.png'><img src=plain.gif>")).toEqual(['a b.png', 'plain.gif'])
    expect(f('<img src="A &amp; B.png">')).toEqual(['A & B.png'])
    expect(htmlToText('&#x3b1; and &#946; &#99999999;').text).toBe('α and β')
  })

  it('reads Basic, reversed, cloze, sub-decks, pictures and progress', async () => {
    const pkg = await readAnkiPackage(await makeApkg(), 'Pharm.apkg', new Date(Date.UTC(2026, 11, 22)))
    expect(pkg.cards).toHaveLength(6)
    expect(pkg.decks.map((x) => x.name).sort()).toEqual(['Pharm · ANS', 'Pharm · Autacoids'])
    const atro = pkg.cards.find((c) => c.front === 'Atropine')!
    expect(atro.back).toContain('muscarinic')
    expect(atro.back).not.toContain('Atropine') // the answer side's repeated question is cut
    const rev = pkg.cards.filter((c) => c.front === 'acetylcholine' || c.front === 'ACh')
    expect(rev).toHaveLength(2)
    const c1 = pkg.cards.find((c) => c.front.includes('acts on') && c.front.indexOf('[…]') < 5)!
    expect(c1.back).toContain('Epinephrine')
    expect(c1.front).toContain('α and β') // only the c1 blank is hidden
    const hist = pkg.cards.find((c) => c.front.startsWith('Histamine'))!
    expect(hist.frontImages).toEqual(['mast.png'])
    expect(pkg.media.get('mast.png')?.length).toBe(7)
    expect(hist.progress).toMatchObject({ interval: 12, ease: 2.6, reps: 5, due: '2027-01-10' })
    expect(atro.progress).toBeNull()
  })

  it('previews and imports with or without Anki progress, pictures into files', async () => {
    const f = new File([(await makeApkg()) as BlobPart], 'Pharm.apkg')
    const p = await previewCardsFile(f)
    expect(p.error).toBeUndefined()
    expect(p).toMatchObject({ kind: 'anki', total: 6, pictures: 1 })
    const r = await confirmCardsImport(p.importId, { keepProgress: true })
    expect(r.added).toBe(6)
    const cards = await db.cards.where('deck').equals('Pharm · Autacoids').toArray()
    expect(cards).toHaveLength(1)
    expect(cards[0].interval).toBe(12)
    expect(cards[0].source).toBe('anki')
    const pic = await db.files.get(cards[0].frontImages![0])
    expect(pic?.type).toBe('image/png')
    // into one deck, fresh
    const p2 = await previewCardsFile(new File([(await makeApkg()) as BlobPart], 'Pharm.apkg'))
    await confirmCardsImport(p2.importId, { keepProgress: false, into: 'All pharm' })
    const all = await db.cards.where('deck').equals('All pharm').toArray()
    expect(all).toHaveLength(6)
    expect(all.every((c) => c.interval === 0 && c.reps === 0)).toBe(true)
  })

  it('exports a deck as an .apkg that reads back (with its picture)', async () => {
    const f = await exportAnkiDeck('Pharm · Autacoids')
    expect(f.name).toBe('Pharm · Autacoids.apkg')
    const back = await readAnkiPackage(new Uint8Array(await f.arrayBuffer()), f.name)
    expect(back.cards).toHaveLength(1)
    expect(back.cards[0].back).toContain('mast cells')
    expect(back.cards[0].frontImages).toHaveLength(1)
    expect(back.cards[0].progress?.interval).toBe(12)
  })

  it('cloze blanks', () => {
    expect(renderCloze('{{c1::Na+}} in, {{c2::K+::cation}} out', 2)).toEqual({ q: expect.stringContaining('[cation]'), a: expect.stringContaining('K+') })
  })

  it('says so when a file is not an Anki deck', async () => {
    const p = await previewCardsFile(new File([new Uint8Array([1, 2, 3])], 'broken.apkg'))
    expect(p.error).toBeTruthy()
  })
})

describe('Cards from text', () => {
  it('guesses the separator: tab (Quizlet), comma (CSV with quotes), "::"', () => {
    expect(parseCardsText('Atropine\tmuscarinic antagonist\nACh\tacetylcholine').rows).toEqual([
      ['Atropine', 'muscarinic antagonist'],
      ['ACh', 'acetylcholine'],
    ])
    const csv = parseCardsText('Front,Back\n"Epinephrine, adrenaline","α, β agonist"\nACh,"acetyl\ncholine"')
    expect(csv.separator).toBe('comma')
    expect(csv.rows).toEqual([
      ['Epinephrine, adrenaline', 'α, β agonist'],
      ['ACh', 'acetyl\ncholine'],
    ])
    expect(parseCardsText('กี่ :: how many\nยา :: drug').rows[0]).toEqual(['กี่', 'how many'])
  })

  it("reads Anki's plain-text export headers", () => {
    const t = '#separator:tab\n#html:true\nAtropine\tmuscarinic <b>antagonist</b><br>M1–M5\n'
    expect(parseCardsText(t).rows).toEqual([['Atropine', 'muscarinic antagonist\nM1–M5']])
  })

  it('imports a text file into a deck named after it, and exports a deck as text', async () => {
    const p = await previewCardsFile(new File(['term\tdefinition\nPFK-1\trate-limiting enzyme of glycolysis'], 'Biochem_quiz.txt'))
    expect(p).toMatchObject({ kind: 'text', total: 1, separator: 'tab' })
    await confirmCardsImport(p.importId, { keepProgress: false })
    const f = await deckAsText('Biochem quiz')
    expect(await f.text()).toBe('PFK-1 :: rate-limiting enzyme of glycolysis\n')
  })

  it('makes a deck from typed lines, named from the first card', async () => {
    const r = await makeDeckFromLines('Atropine :: muscarinic antagonist\nPilocarpine :: muscarinic agonist')
    expect(r).toEqual({ deck: 'Atropine', added: 2 })
    const r2 = await makeDeckFromLines('Atropine :: again')
    expect(r2.deck).toBe('Atropine 2')
  })
})
