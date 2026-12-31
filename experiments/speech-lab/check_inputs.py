"""Validate the immutable reading reference and list local private takes."""
import hashlib
import json
from pathlib import Path
import re

LAB = Path(__file__).resolve().parent
FIXTURE = LAB / 'fixtures' / 'tom-sawyer-en-001.json'
manifest = json.loads(FIXTURE.read_text(encoding='utf-8'))
reference = FIXTURE.with_name(manifest['reference_file']).read_bytes()
assert hashlib.sha256(reference).hexdigest() == manifest['sha256'], 'Reference checksum mismatch'
book = json.loads((LAB.parent.parent / manifest['source_asset']).read_text(encoding='utf-8'))
chapter = book['chapters'][manifest['chapter_index_zero_based']]
assert chapter['title'] == manifest['chapter_title'], 'Chapter mismatch'
paragraphs = chapter['paragraphs'][manifest['paragraph_start_index_zero_based']:manifest['paragraph_end_index_exclusive']]
assert ('\n\n'.join(paragraphs) + '\n').encode('utf-8') == reference, 'Reference differs from book asset'
print(f"Reference OK: {manifest['id']} ({manifest['display_word_count']} words)")
folder = LAB / 'recordings' / manifest['id']
formats = {'.m4a', '.wav', '.mp3', '.flac', '.ogg', '.webm'}
takes = {}
invalid = []
for audio in sorted(folder.glob('*')):
    if not audio.is_file() or audio.suffix.lower() not in formats:
        continue
    if not re.fullmatch(r'speaker-\d{2,}-(natural|slow)', audio.stem) or audio.stem in takes or audio.stat().st_size == 0:
        invalid.append(audio.name)
        continue
    takes[audio.stem] = audio
    print(f"{audio.name}: {'transcript present' if audio.with_suffix('.txt').is_file() else 'transcript not yet supplied'}")
print(f"{len(takes)} takes, {len({stem.rsplit('-', 1)[0] for stem in takes})} speakers")
if invalid:
    raise SystemExit('Invalid, duplicate or empty recording(s): ' + ', '.join(invalid))
if not takes:
    print(f'No recordings yet. Put audio in {folder.relative_to(LAB.parent.parent)}')
