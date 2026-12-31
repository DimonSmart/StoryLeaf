"""Validate the immutable reading reference and list local takes."""
import hashlib
import json
from pathlib import Path
import re

LAB = Path(__file__).resolve().parent
FIXTURE = LAB / 'fixtures' / 'tom-sawyer-en-001.json'
FORMATS = {'.m4a', '.wav', '.mp3', '.flac', '.ogg', '.webm'}


def load_reference():
    manifest = json.loads(FIXTURE.read_text(encoding='utf-8'))
    reference = FIXTURE.with_name(manifest['reference_file']).read_bytes()
    if hashlib.sha256(reference).hexdigest() != manifest['sha256']:
        raise ValueError('Reference checksum mismatch')
    book = json.loads((LAB.parent.parent / manifest['source_asset']).read_text(encoding='utf-8'))
    chapter = book['chapters'][manifest['chapter_index_zero_based']]
    if chapter['title'] != manifest['chapter_title']:
        raise ValueError('Chapter mismatch')
    paragraphs = chapter['paragraphs'][manifest['paragraph_start_index_zero_based']:manifest['paragraph_end_index_exclusive']]
    if ('\n\n'.join(paragraphs) + '\n').encode('utf-8') != reference:
        raise ValueError('Reference differs from book asset')
    return manifest, reference.decode('utf-8'), LAB / 'recordings' / manifest['id']


def speaker_for_stem(stem):
    # Legacy speaker-01-natural uses speaker-01 as ID. A named/anonymous
    # recording group (Mike-01-natural, Mike-02-natural) uses the prefix as ID.
    legacy = re.fullmatch(r'(speaker-\d{2,})-(natural|slow)', stem, re.I)
    if legacy:
        return legacy.group(1).lower()
    match = re.fullmatch(r'([A-Za-z0-9][A-Za-z0-9_-]*?)-\d{2,}-(natural|slow)', stem, re.I)
    return match.group(1).lower() if match else None


def recordings(folder):
    takes, invalid = [], []
    seen = set()
    for audio in sorted(folder.glob('*')):
        if not audio.is_file() or audio.suffix.lower() not in FORMATS:
            continue
        speaker = speaker_for_stem(audio.stem)
        if not speaker or audio.stem.lower() in seen or audio.stat().st_size == 0:
            invalid.append(audio.name)
            continue
        seen.add(audio.stem.lower())
        takes.append((audio, speaker))
    if invalid:
        raise ValueError('Invalid, duplicate or empty recording(s): ' + ', '.join(invalid))
    return takes


def main():
    manifest, _, folder = load_reference()
    print(f"Reference OK: {manifest['id']} ({manifest['display_word_count']} words)")
    takes = recordings(folder)
    for audio, speaker in takes:
        print(f"{audio.name}: speaker={speaker}; {'transcript present' if audio.with_suffix('.txt').is_file() else 'transcript not yet supplied'}")
    print(f"{len(takes)} takes, {len({speaker for _, speaker in takes})} speakers")
    if not takes:
        print(f'No recordings yet. Put audio in {folder.relative_to(LAB.parent.parent)}')


if __name__ == '__main__':
    main()
