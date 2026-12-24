# Erzeugt den Auszug der Symbolschriften (Zeichen, die Cascadia Mono fehlen) und die Strichtabelle in Lines.swift. Braucht fontTools; die vier Schriftdateien liegen daneben.
import sys, unicodedata
from fontTools.ttLib import TTFont
from fontTools import subset
have = set(TTFont('CascadiaMono-Regular.otf').getBestCmap())
ranges = [(0x2010,0x206F),(0x2100,0x214F),(0x2190,0x23FF),(0x2460,0x24FF),(0x25A0,0x27BF),(0x2900,0x297F),(0x2B00,0x2BFF),(0x1F780,0x1F7D8),(0x1F5D8,0x1F5F9),(0x1F800,0x1F8AD)]
want = {c for a,b in ranges for c in range(a,b+1)} - have
got = set()
for f in ['NotoSansSymbols2-Regular.ttf','NotoSansSymbols-Regular.ttf']:
  font = TTFont(f); keep = (want & set(font.getBestCmap())) - got; got |= keep
  o = subset.Options(); o.layout_features=[]; o.hinting=False; o.notdef_outline=True; o.name_IDs=['*']; o.name_languages=['*']
  s = subset.Subsetter(o); s.populate(unicodes=keep); s.subset(font); out = f.replace('-Regular','-Werkbank'); font.save(out)
  print(out, len(keep))
print('ohne Schrift:', ''.join(chr(c) for c in sorted(want-got) if unicodedata.category(chr(c)) not in ('Cn','Zs','Cf','Zl','Zp')))
# Strichzeichen: links, rechts, oben, unten; 0 nichts, 1 dünn, 2 dick, 3 doppelt
W={'LIGHT':1,'HEAVY':2,'DOUBLE':3,'SINGLE':1}; D={'LEFT':[0],'RIGHT':[1],'UP':[2],'DOWN':[3],'HORIZONTAL':[0,1],'VERTICAL':[2,3]}
out=[]
for c in range(0x2500,0x2580):
  n=unicodedata.name(chr(c)).replace('BOX DRAWINGS ','')
  if any(k in n for k in ('DASH','ARC','DIAGONAL')): out.append('....'); continue
  v=[0,0,0,0]; parts=n.split(' AND '); weight=None
  toks=[p.split() for p in parts]
  common=[W[t] for t in toks[0] if t in W]
  lead = toks[0][0] in W and not any(t in W for p in toks[1:] for t in p)
  cur=None
  for p in toks:
    w=[W[t] for t in p if t in W]; d=[x for t in p if t in D for x in D[t]]
    if w: cur=w[0]
    for x in d: v[x]=(common[0] if lead else (w[0] if w else None))
  if None in v:
    # „DOWN LIGHT AND RIGHT UP HEAVY“ trägt die Stärke immer im selben Teil; fehlt sie, gilt die folgende
    nxt=[W[t] for p in toks for t in p if t in W][-1]; v=[nxt if x is None else x for x in v]
  out.append(''.join(map(str,v)))
print(' '.join(out))
