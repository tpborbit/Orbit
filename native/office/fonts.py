"""The fonts Word and PowerPoint files are drawn with (all OFL/Apache): small copies, names kept for the metric twins,
and "Samut Sarabun": Google's Sarabun at TH Sarabun's size, every letter as wide as TH Sarabun New's, so lines end where Word ends them."""
import glob,os,sys,tempfile
from fontTools.ttLib import TTFont
from fontTools import subset,merge
T=os.environ.get('FONT_SOURCES','.')+'/'; OUT=sys.argv[1]; os.makedirs(OUT,exist_ok=True)
def name(t,fam,sty):
    n=t['name']
    for i in (16,17,21,22,25): n.removeNames(nameID=i)
    for i,v in ((1,fam),(2,sty),(3,fam+' '+sty),(4,fam+' '+sty),(6,(fam+'-'+sty).replace(' ',''))): n.setName(v,i,3,1,0x409); n.setName(v,i,1,0,0)
def join(files):
    tmp=[]
    for f in files:
        t=TTFont(f); t.flavor=None; p=tempfile.mktemp('.ttf'); t.save(p); tmp.append(p)
    o=merge.Options(); o.drop_tables+=['DSIG']; return merge.Merger(options=o).merge(tmp)
K=.981/1.5 # measured on a PDF that Word made
for w,it,of,sty in((400,'normal','THSarabunNew-webfont','Regular'),(700,'normal','THSarabunNew_bold-webfont','Bold'),(400,'italic','THSarabunNew_italic-webfont','Italic'),(700,'italic','THSarabunNew_bolditalic-webfont','Bold Italic')):
    F=T+f'fontsource-sarabun-6.0.2/package/files/sarabun-%s-{w}-{it}.woff2'
    t=join([F%'latin',F%'thai']); u=t['head'].unitsPerEm
    o=TTFont(T+f'font-th-sarabun-new-1.0.0/package/fonts/{of}.ttf'); oc=o.getBestCmap(); c=t.getBestCmap(); hm=t['hmtx']; gl=t['glyf']
    done=set()
    for k,g in c.items():
        if g in done or k not in oc: continue
        done.add(g); a,l=hm[g]; b=round(o['hmtx'][oc[k]][0]*u/2048)
        if a==0 or b==0 or a==b: continue
        d=(b-a)//2; q=gl[g]
        if q.isComposite():
            for comp in q.components: comp.x+=d
        elif q.numberOfContours>0: q.coordinates.translate((d,0))
        q.recalcBounds(gl); hm[g]=(b,l+d)
    # ring + tone mark stay two glyphs (the marks stack by themselves): a joined one reads as no letter in the PDF
    for lk in t['GSUB'].table.LookupList.Lookup:
        for st in lk.SubTable:
            st=getattr(st,'ExtSubTable',st)
            for a in list(getattr(st,'ligatures',{})):
                keep=[x for x in st.ligatures[a] if 'uni0E4D' not in (a,*x.Component)]
                if keep: st.ligatures[a]=keep
                else: del st.ligatures[a]
    t['head'].unitsPerEm=round(u/K)
    A=round(o['hhea'].ascent/2048*u); D=round(-o['hhea'].descent/2048*u)
    h=t['hhea']; h.ascent,h.descent,h.lineGap=A,-D,0; q=t['OS/2']; q.sTypoAscender,q.sTypoDescender,q.sTypoLineGap,q.usWinAscent,q.usWinDescent=A,-D,0,A,D
    name(t,'Samut Sarabun',sty); t.save(f'{OUT}/SamutSarabun-{sty.replace(" ","")}.ttf')
    # TH SarabunPSK: the same letters, closer lines
    A,D,G=round(.85*u/K),round(.25*u/K),round(.03*u/K)
    h.ascent,h.descent,h.lineGap=A,-D,G; q.sTypoAscender,q.sTypoDescender,q.sTypoLineGap,q.usWinAscent,q.usWinDescent=A,-D,G,A,D
    name(t,'Samut Sarabun PSK',sty); t.save(f'{OUT}/SamutSarabunPSK-{sty.replace(" ","")}.ttf')
    if sty=='Regular': print('digit',hm[c[0x31]][0]/round(u/K),'line',(A+D)/round(u/K))
for w,sty in((400,'Regular'),(700,'Bold')):
    F=T+f'fontsource-noto/package/files/noto-sans-thai-%s-{w}-normal.woff2'
    t=join([F%'latin',F%'thai']); name(t,'Noto Sans Thai',sty); t.save(f'{OUT}/NotoSansThai-{sty}.ttf')
U=[*range(0x20,0x250),*range(0x2b0,0x370),*range(0x370,0x400),*range(0x400,0x460),*range(0x1e00,0x1f00),*range(0x2000,0x2070),*range(0x2070,0x20d0),*range(0x2100,0x2200),*range(0x2200,0x2300),*range(0x2300,0x2330),*range(0x2500,0x2700),0xf0b7,0xfb01,0xfb02,0xfffd]
for p in sys.argv[2:]:
    op=subset.Options(); op.layout_features=['*']; op.hinting=False; op.name_IDs=['*']; op.notdef_outline=True; op.drop_tables+=['DSIG']
    t=TTFont(p); s=subset.Subsetter(op); s.populate(unicodes=U); s.subset(t); t.save(OUT+'/'+os.path.basename(p))
