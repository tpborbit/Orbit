#!/usr/bin/env python3
"""Offline Look Up packs for Samut: the first paragraphs of Wikipedia articles, from a Kiwix "mini" ZIM file.

  pip install libzim lxml
  python3 build.py medicine.zim en-medicine.samutpack en [most letters per article]

A pack is an SQLite file:
  meta(k, v)              name, lang, date, count, licence
  titles(key, id)         every title and other name (redirect), as key() makes it
  articles(id, title, block, at, len)   where its text is: bytes in the unpacked block
  blocks(id, data)        XZ; texts of neighbouring articles together, UTF-8
The text is Wikipedia's (CC BY-SA 4.0): the app names it and links to the article.
"""
import lzma, os, re, sqlite3, sys, unicodedata
from multiprocessing import Pool

from libzim.reader import Archive
from lxml import html as LH

BLOCK = 96_000
SKIP = {'style', 'script', 'sup', 'table', 'figure', 'math', 'audio', 'video'}


def key(s):
    """the same in Swift (OfflineWiki.key): no accents, small letters, - and _ as spaces"""
    s = unicodedata.normalize('NFKD', s) if not re.search('[\u0e00-\u0e7f]', s) else unicodedata.normalize('NFC', s)
    s = ''.join(c for c in s if not (0x300 <= ord(c) <= 0x36F)).lower()
    s = re.sub('[-_\u2010-\u2015\u2019\'"“”]', ' ', s)
    return ' '.join(s.split())


def words(el, out):
    if not isinstance(el.tag, str) or el.tag in SKIP:
        return
    c = el.get('class') or ''
    if 'noprint' in c or 'reference' in c or 'mw-empty-elt' in c or 'display:none' in (el.get('style') or '').replace(' ', ''):
        return
    if el.text:
        out.append(el.text)
    for k in el:
        words(k, out)
        if k.tail:
            out.append(k.tail)


def clean(t):
    t = re.sub(r'\s+', ' ', t).strip()
    # what's left of a sound button or a removed note: "( ; ...)", "(, ...)", "()"
    t = re.sub(r'\(\s*[;,:]\s*', '(', t)
    t = re.sub(r'\s*\(\s*\)', '', t)
    return re.sub(r'\s+([,.;)])', r'\1', t)


def lead(h, most):
    i = h.find('<section data-mw-section-id="0"')
    if i < 0:
        return None
    j = h.find('</section>', i)
    if 'id="disambigbox"' in h or 'class="dmbox' in h or 'disambiguation' in h[max(0, h.find('<body')):][:300]:
        return None
    try:
        root = LH.fromstring(h[i:j if j > 0 else len(h)])
    except Exception:
        return None
    paras, n = [], 0
    for el in root:
        if el.tag not in ('p', 'ul', 'ol'):
            continue
        if el.tag == 'p':
            o = []
            words(el, o)
            t = clean(''.join(o))
        else:
            rows = []
            for li in el.iter('li'):
                o = []
                words(li, o)
                r = clean(''.join(o))
                if r:
                    rows.append('• ' + r)
            t = '\n'.join(rows)
            if not paras:
                continue
        if not t:
            continue
        if n and n + len(t) > most:
            break
        paras.append(t)
        n += len(t)
    text = '\n\n'.join(paras)
    return text[: most * 3] if len(text) > 30 else None


arch = None


def start(path):
    global arch
    arch = Archive(path)


def get(i):
    return (getattr(arch, '_get_entry_by_id', None) or arch.get_entry_by_id)(i)


def work(a):
    lo, hi, most = a
    arts, names = [], []
    for i in range(lo, hi):
        try:
            e = get(i)
            if e.is_redirect:
                t = e
                for _ in range(4):
                    if not t.is_redirect:
                        break
                    t = t.get_redirect_entry()
                names.append((e.title, t.path))
                continue
            it = e.get_item()
            if not it.mimetype.startswith('text/html'):
                continue
            text = lead(bytes(it.content).decode('utf-8', 'replace'), most)
            if text:
                arts.append((e.path, e.title, text))
        except Exception:
            continue
    return arts, names


def main():
    src, out, lang = sys.argv[1:4]
    most = int(sys.argv[4]) if len(sys.argv) > 4 else 4000
    a = Archive(src)
    total = a.all_entry_count
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript('''pragma page_size=4096; pragma journal_mode=off; pragma synchronous=off;
      create table meta(k text primary key, v) without rowid;
      create table articles(id integer primary key, title text, block int, at int, len int);
      create table blocks(id integer primary key, data blob);
      create temp table names(key text, path text, title text);
      create temp table paths(path text primary key, id int) without rowid;''')
    n = b = 0
    buf = bytearray()

    def flush():
        nonlocal b, buf
        if buf:
            db.execute('insert into blocks values(?,?)', (b, lzma.compress(bytes(buf), format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, preset=9 | lzma.PRESET_EXTREME)))
            b += 1
            buf = bytearray()

    step = 2000
    with Pool(os.cpu_count(), start, (src,)) as pool:
        for k, (arts, names) in enumerate(pool.imap(work, [(i, min(total, i + step), most) for i in range(0, total, step)])):
            for path, title, text in arts:
                d = text.encode()
                if len(buf) + len(d) > BLOCK:
                    flush()
                db.execute('insert into articles values(?,?,?,?,?)', (n, title, b, len(buf), len(d)))
                db.execute('insert or ignore into paths values(?,?)', (path, n))
                buf += d
                n += 1
            db.executemany('insert into names values(?,?,?)', [(key(t), p, t) for t, p in names if key(t)])
            if k % 50 == 0:
                print(k * step, 'of', total, n, 'articles', flush=True)
    flush()
    db.executescript('''create table titles(key text primary key, id int) without rowid;''')
    db.executemany('insert or ignore into titles values(?,?)', ((key(t), i) for i, t in db.execute('select id, title from articles').fetchall()))
    db.execute('insert or ignore into titles select n.key, p.id from names n join paths p on p.path = n.path order by n.key')
    date = a.get_metadata('Date').decode()
    names = db.execute('select count(*) from titles').fetchone()[0]
    db.executemany('insert into meta values(?,?)', [('version', 1), ('lang', lang), ('date', date), ('count', n), ('names', names), ('licence', 'Text from Wikipedia, CC BY-SA 4.0')])
    db.commit()
    db.execute('drop table temp.names')
    db.execute('drop table temp.paths')
    db.commit()
    db.execute('vacuum')
    db.close()
    print(out, n, 'articles', names, 'names', os.path.getsize(out) // 1_000_000, 'MB')


if __name__ == '__main__':
    main()
