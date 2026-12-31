"""Offline StoryLeaf Speech Lab; never sends recordings to an external API."""
import argparse
import hashlib
import importlib.metadata
import json
import platform
import re
import subprocess
import time
from pathlib import Path

from check_inputs import load_reference, recordings

# Match the English book tokenizer: internal apostrophes/hyphens stay together.
WORD = re.compile(r"[A-Za-z0-9]+(?:['’\-][A-Za-z0-9]+)*")
VARIANTS = {"don't": "do not", "can't": "can not", "i'm": "i am",
            "it's": "it is", "we're": "we are"}


def words(text):
    return [m.group().lower().replace("’", "'") for m in WORD.finditer(text)]


def forms(word):
    yield [word]
    if "-" in word:
        yield word.split("-")
    if word in VARIANTS:
        yield VARIANTS[word].split()


def align(reference, hypothesis):
    """Minimum unit-cost edit path with exact declared multi-token spoken forms.

    Matches credit each reference position at most once. A skipped/substituted
    word is not credited. This retrospective algorithm has no ASR context bias.
    """
    n, m = len(reference), len(hypothesis)
    cost = [[(n + m + 1, 0)] * (m + 1) for _ in range(n + 1)]
    back = [[None] * (m + 1) for _ in range(n + 1)]
    cost[0][0] = (0, 0)

    def add(i, j, ni, nj, label, delta):
        value = (cost[i][j][0] + delta, cost[i][j][1] - (label == "match"))
        if value < cost[ni][nj]:
            cost[ni][nj] = value
            back[ni][nj] = (i, j, label)

    for i in range(n + 1):
        for j in range(m + 1):
            if i < n:
                for form in forms(reference[i]):
                    if hypothesis[j:j + len(form)] == form:
                        add(i, j, i + 1, j + len(form), "match", 0)
                if j < m:
                    add(i, j, i + 1, j + 1, "substitution", 1)
                add(i, j, i + 1, j, "deletion", 1)
            if j < m:
                add(i, j, i, j + 1, "insertion", 1)
    result = []
    i, j = n, m
    while i or j:
        pi, pj, label = back[i][j]
        result.append({"operation": label, "reference_index": pi + 1 if i > pi else None,
                       "reference_cursor": pi, "reference": reference[pi:i],
                       "hypothesis_indices": list(range(pj, j)), "hypothesis": hypothesis[pj:j]})
        i, j = pi, pj
    result.reverse()
    # Mark only inserted words (never credited book positions) that participate
    # in an adjacent duplicated phrase, optionally separated by one word.
    repeated = set()
    for start in range(m):
        for size in range(1, 7):
            phrase = hypothesis[start:start + size]
            if len(phrase) != size:
                continue
            for bridge in (0, 1) if size >= 2 else (0,):
                next_start = start + size + bridge
                if phrase == hypothesis[next_start:next_start + size]:
                    repeated.update(range(start, start + size))
                    repeated.update(range(next_start, next_start + size))
    for op in result:
        if op["operation"] == "insertion":
            idx = op["hypothesis_indices"][0]
            if idx in repeated:
                op["candidate_repeat"] = True
            if idx + 1 < m:
                word, following = hypothesis[idx:idx + 2]
                if len(word) >= 2 and word != following and following.startswith(word):
                    op["candidate_truncated_restart"] = True
    # These are transcript patterns only, not verified spoken disfluencies.
    return result


def metrics(reference, hypothesis, ops):
    counts = {op: sum(x["operation"] == op for x in ops) for op in ("match", "substitution", "deletion", "insertion")}
    hits = counts["match"]
    exact_spoken = sum(len(x["hypothesis"]) for x in ops if x["operation"] == "match")
    precision = exact_spoken / len(hypothesis) if hypothesis else 0
    recall = hits / len(reference) if reference else 0
    return {**counts, "book_words": len(reference), "hypothesis_words": len(hypothesis),
            "candidate_repeat_words": sum(x.get("candidate_repeat", False) for x in ops),
            "candidate_truncated_restarts": sum(x.get("candidate_truncated_restart", False) for x in ops),
            "book_edit_rate": (counts["substitution"] + counts["deletion"] + counts["insertion"]) / len(reference),
            "credited_fraction": recall, "hypothesis_match_fraction": precision,
            "book_alignment_f1": 2 * precision * recall / (precision + recall) if precision + recall else 0,
            "last_matching_book_position": max((x["reference_index"] for x in ops if x["operation"] == "match"), default=0)}


def completion(reference, ops):
    """Provisional experiment policy, deliberately separate from reading quality.

    Requires at least 90% matched positions, start/end evidence, and no
    uninterrupted run of more than eight unmatched book words. Thresholds
    are hypotheses, not a calibrated child-speech product decision.
    """
    n = len(reference)
    matched = {op["reference_index"] for op in ops if op["operation"] == "match"}
    gap = longest_gap = 0
    for i in range(1, n + 1):
        gap = 0 if i in matched else gap + 1
        longest_gap = max(longest_gap, gap)
    anchor = min(5, n)
    required = min(3, anchor)
    start_ok = sum(i in matched for i in range(1, anchor + 1)) >= required
    end_ok = (sum(i in matched for i in range(n - anchor + 1, n + 1)) >= required
              and any(i in matched for i in range(max(1, n - 1), n + 1)))
    coverage_ok = len(matched) * 10 >= n * 9
    complete = bool(n and coverage_ok and start_ok and end_ok and longest_gap <= 8)
    return {"completed": complete, "matched_words": len(matched),
            "assignment_words_credited": n if complete else len(matched),
            "coverage_at_least_90_percent": coverage_ok, "start_anchor": start_ok,
            "end_anchor": end_ok, "longest_unmatched_run": longest_gap,
            "max_allowed_unmatched_run": 8}


def token_word_times(text, tokens, timestamps):
    """Map Parakeet wordpiece starts to recognized words if reconstruction agrees."""
    if len(tokens) != len(timestamps):
        return None
    rebuilt, char_times = "", []
    for token, at in zip(tokens, timestamps):
        token = token.replace("▁", " ")
        rebuilt += token
        char_times.extend([float(at)] * len(token))
    if words(rebuilt) != words(text):
        return None
    return [char_times[match.end() - 1] for match in WORD.finditer(rebuilt)]


def annotate_times(ops, times):
    if times is None:
        return
    previous = None
    for op in ops:
        indices = op["hypothesis_indices"]
        if indices:
            previous = times[indices[-1]]
            op["estimated_recognition_time"] = previous
        elif previous is not None:
            op["preceding_recognized_word_time"] = previous


def progress(ops, times, duration):
    if times is None:
        return None
    # Retrospective checkpoints from final word timestamps, not streaming latency.
    completed = [(max(times[i] for i in x["hypothesis_indices"]), x["reference_index"])
                 for x in ops if x["operation"] == "match"]
    checkpoints = [float(t) for t in range(10, int(duration) + 1, 10)] + [duration]
    return [{"seconds": t, "credited_words": sum(at <= t for at, _ in completed),
             "frontier": max((idx for at, idx in completed if at <= t), default=0)} for t in checkpoints]


def decode_pcm(path):
    import numpy as np
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path),
                                   "-ac", "1", "-ar", "16000", "-f", "f32le", "-"])
    return np.frombuffer(raw, dtype="<f4").copy()


def file_sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def parakeet(model, threads):
    import sherpa_onnx
    provider = f"cpu:{model / 'ort.config'}" if (model / "ort.config").exists() else "cpu"
    engine = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=str(model / "encoder.int8.onnx"), decoder=str(model / "decoder.int8.onnx"),
        joiner=str(model / "joiner.int8.onnx"), tokens=str(model / "tokens.txt"),
        model_type="nemo_transducer", num_threads=threads, provider=provider)

    def decode(pcm):
        stream = engine.create_stream()
        stream.accept_waveform(16000, pcm)
        engine.decode_stream(stream)
        result = stream.result
        times = token_word_times(result.text, list(result.tokens), list(result.timestamps))
        return result.text, times, {"tokens": list(result.tokens), "timestamps": list(result.timestamps)}

    return decode


def whisper(model, threads):
    from faster_whisper import WhisperModel
    engine = WhisperModel(str(model), device="cpu", compute_type="int8",
                          cpu_threads=threads, local_files_only=True)

    def decode(pcm):
        chunks, _ = engine.transcribe(pcm, language="en", beam_size=5,
                                      word_timestamps=True, vad_filter=False,
                                      condition_on_previous_text=False)
        segments = list(chunks)
        text = "".join(s.text for s in segments)
        timed_words = [(w.word, w.end) for s in segments for w in s.words]
        ts = [float(end) for word, end in timed_words for _ in words(word)]
        return text, ts if words(" ".join(w for w, _ in timed_words)) == words(text) else None, {
            "word_intervals": [{"word": word, "end": end} for word, end in timed_words]}

    return decode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", choices=["parakeet", "whisper"], required=True)
    parser.add_argument("--model-dir", type=Path, required=True, help="Local model directory, already downloaded")
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--negative-controls", action="store_true",
                        help="Also test an incomplete prefix and a long middle omission from the first audio")
    args = parser.parse_args()
    if args.threads < 1:
        parser.error("--threads must be positive")
    manifest, reference_text, folder = load_reference()
    reference = words(reference_text)
    assert len(reference) == manifest["display_word_count"]
    sources = recordings(folder)
    if not sources:
        parser.error("No valid recordings")
    model = args.model_dir.resolve()
    if not model.is_dir():
        parser.error("--model-dir must be a local directory")
    init = time.perf_counter()
    decode = (parakeet if args.backend == "parakeet" else whisper)(model, args.threads)
    init = time.perf_counter() - init
    out = {"backend": args.backend, "package": importlib.metadata.version("sherpa-onnx" if args.backend == "parakeet" else "faster-whisper"),
           "model": model.name, "threads": args.threads, "model_init_seconds": init,
           "platform": platform.platform(), "reference": manifest["id"], "reference_sha256": manifest["sha256"],
           "model_file_sha256": {p.name: file_sha(p) for p in sorted(model.iterdir()) if p.is_file()},
           "warning": "Hypotheses and book alignment are not verified spoken transcripts; book edit rate is not ASR WER. Parakeet time estimates are last wordpiece start times, not precise word ends.",
           "takes": []}

    def save():
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    for path, speaker_id in sources:
        tic = time.perf_counter()
        pcm = decode_pcm(path)
        decode_seconds = time.perf_counter() - tic
        duration = len(pcm) / 16000
        start = time.perf_counter()
        text, times, detail = decode(pcm)
        inference = time.perf_counter() - start
        hyp = words(text)
        ops = align(reference, hyp)
        annotate_times(ops, times)
        score = metrics(reference, hyp, ops)
        item = {"file": path.name, "speaker": speaker_id, "audio_sha256": file_sha(path),
                "audio_seconds": duration, "audio_decode_seconds": decode_seconds, "inference_seconds": inference,
                "rtf": inference / duration, "hypothesis_not_gold": text.strip(), "book_alignment": score,
                "alignment": ops, "completion_policy_v0": completion(reference, ops),
                "retrospective_progress": progress(ops, times, duration), "timestamps": detail}
        if path.with_suffix(".txt").is_file():
            spoken = words(path.with_suffix(".txt").read_text(encoding="utf-8"))
            human_ops = align(spoken, hyp)
            item["spoken_sidecar_alignment_not_verified_gold"] = metrics(spoken, hyp, human_ops)
        out["takes"].append(item)
        save()
        print(path.name, f"{duration:.2f}s audio; {inference:.2f}s inference; RTF {item['rtf']:.3f}", score, flush=True)
        print(item["hypothesis_not_gold"], flush=True)

    if args.negative_controls:
        import numpy as np
        source, _ = sources[0]
        pcm = decode_pcm(source)
        duration = len(pcm) / 16000
        out["negative_controls"] = []
        derived = [
            ("prefix_75_percent", pcm[:int(len(pcm) * .75)], "retain first 75% of source"),
            ("omit_middle_20_percent", np.concatenate([pcm[:int(len(pcm) * .4)], pcm[int(len(pcm) * .6):]]),
             "remove central 20% of source"),
        ]
        for label, sample, transformation in derived:
            start = time.perf_counter()
            text, _, _ = decode(sample)
            elapsed = time.perf_counter() - start
            hyp = words(text)
            ops = align(reference, hyp)
            result = {"control": label, "source_file": source.name, "source_sha256": file_sha(source),
                      "source_seconds": duration, "transformation": transformation, "audio_seconds": len(sample) / 16000,
                      "inference_seconds": elapsed, "hypothesis_not_gold": text.strip(),
                      "book_alignment": metrics(reference, hyp, ops), "completion_policy_v0": completion(reference, ops)}
            out["negative_controls"].append(result)
            save()
            print(label, result["completion_policy_v0"], flush=True)


if __name__ == "__main__":
    main()
