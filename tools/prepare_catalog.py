"""Reproducibly prepare the two verified public-domain source texts.
Usage: python tools/prepare_catalog.py TOM.txt FILIPOK.html
No network or Python runtime is needed by the app.
"""
from pathlib import Path
import re, json, html, hashlib, sys
out=Path('assets/books')
tom=Path(sys.argv[1]).read_text(encoding='utf-8-sig')
# Complete narrative including preface and conclusion; exclude table of contents
# and illustration index; Gutenberg licence included separately.
start=tom.index('\nPREFACE\n')
end=tom.index('*** END OF THE PROJECT GUTENBERG EBOOK')
raw=tom[start:end]
sections=re.split(r'^((?:CHAPTER [IVXLCDM]+)|PREFACE|CONCLUSION)\s*$',raw,flags=re.M)
chapters=[]
for title,body in zip(sections[1::2],sections[2::2]):
    paragraphs=[' '.join(x.split()).replace('_','') for x in re.split(r'\n\s*\n',body.strip()) if x.strip()]
    chapters.append({'title':title.title(),'paragraphs':paragraphs})
assert len(chapters)==37, len(chapters)
def write(id,title,author,language,chapters,source):
    payload=dict(id=id,title=title,author=author,language=language,chapters=chapters,source=source)
    (out/(id+'.json')).write_text(json.dumps(payload,ensure_ascii=False,indent=1)+'\n')
write('tom-sawyer-1876-v1','The Adventures of Tom Sawyer','Mark Twain','en',chapters,'https://www.gutenberg.org/ebooks/74')
# Extract author text from the content block, not editorial page metadata.
page=Path(sys.argv[2]).read_text()
body=page.split('<div class="indent">',1)[1].split('</div>',1)[0]
paras=[html.unescape(re.sub(r'<[^>]+>','',p)).strip() for p in re.findall(r'<p>(.*?)</p>',body,re.S)]
assert len(paras)==10, len(paras)
write('filipok-1875-v1','Филипок','Лев Толстой','ru',[dict(title='Филипок',paragraphs=paras)],'https://ru.wikisource.org/wiki/Филипок_(Толстой)')
(out/'GUTENBERG-LICENSE.txt').write_text(tom[end:])
for p in sorted(out.glob('*.json')):
    print(p,hashlib.sha256(p.read_bytes()).hexdigest())
