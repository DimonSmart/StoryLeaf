"""Local closed-set voice-sample discrimination; no identity inference or network calls."""
import argparse
import hashlib
import json
import subprocess
from pathlib import Path

import numpy as np
import sherpa_onnx as sherpa

RATE = 16000


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def decode(path):
    return np.frombuffer(subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le",
        "-ac", "1", "-ar", str(RATE), "pipe:1"
    ]), dtype="<f4").copy()


def voiced(samples, model):
    config = sherpa.VadModelConfig()
    config.silero_vad.model = str(model)
    config.sample_rate = RATE
    config.num_threads = 2
    assert config.validate()
    vad = sherpa.VoiceActivityDetector(config, 60.0)
    clips = []
    for start in range(0, len(samples), config.silero_vad.window_size):
        vad.accept_waveform(samples[start:start + config.silero_vad.window_size])
        while not vad.empty():
            clips.append(np.asarray(vad.front.samples, dtype=np.float32))
            vad.pop()
    vad.flush()
    while not vad.empty():
        clips.append(np.asarray(vad.front.samples, dtype=np.float32))
        vad.pop()
    if not clips:
        raise ValueError("VAD returned no voice")
    return np.concatenate(clips)


def unit(a):
    return a / np.linalg.norm(a)


def embeddings(samples, seconds, extractor):
    n = int(seconds * RATE)
    out = []
    for start in range(0, len(samples) - n + 1, n):
        stream = extractor.create_stream()
        stream.accept_waveform(RATE, samples[start:start+n])
        stream.input_finished()
        if not extractor.is_ready(stream):
            raise ValueError("Insufficient speaker samples")
        out.append(unit(np.asarray(extractor.compute(stream), dtype=np.float64)))
    if len(out) < 4:
        raise ValueError("At least four nonoverlapping chunks needed per take")
    return out


def score(a, b):
    return float(np.dot(a, b))


def stats(values):
    return {"n": len(values), "min": min(values), "mean": float(np.mean(values)),
            "max": max(values), "p05": float(np.quantile(values, .05)),
            "p95": float(np.quantile(values, .95))}


def evaluate(files, labels, seconds, extractor, vad_model):
    by_file = {}
    durations = {}
    for path, lab in zip(files, labels):
        data = decode(path)
        speech = voiced(data, vad_model)
        vecs = embeddings(speech, seconds, extractor)
        by_file[path.name] = (lab, vecs)
        durations[path.name] = {"label": lab, "seconds": len(data)/RATE,
                                "voiced_seconds": len(speech)/RATE, "chunks": len(vecs),
                                "sha256": sha(path)}
    groups = sorted(set(labels))
    enrolled = {}
    tests = []
    for lab in groups:
        takes = [(name, vecs) for name, (label, vecs) in by_file.items() if label == lab]
        first, vecs = takes[0]
        cut = len(vecs)//2
        enrolled[lab] = vecs[:cut]
        tests.extend((lab, first, "held-out same take", v) for v in vecs[cut:])
        for name, vecs in takes[1:]:
            tests.extend((lab, name, "independent take", v) for v in vecs)
    centers = {key: unit(np.mean(vals, axis=0)) for key, vals in enrolled.items()}
    # Exploratory threshold solely from leave-one-enrollment-chunk-out scores.
    pos, neg = [], []
    for lab, vecs in enrolled.items():
        for i, v in enumerate(vecs):
            pos.append(score(v, unit(np.mean(vecs[:i]+vecs[i+1:], axis=0))))
            neg.extend(score(v, centers[other]) for other in groups if other != lab)
    threshold = (min(pos)+max(neg))/2
    rows = []
    for lab, name, split, v in tests:
        values = {other: score(v, centers[other]) for other in groups}
        predicted = max(values, key=values.get)
        rows.append({"label": lab, "file": name, "split": split,
                     "scores": values, "predicted": predicted})
    def summarize(rows):
        p = [r["scores"][r["label"]] for r in rows]
        n = [v for r in rows for k,v in r["scores"].items() if k != r["label"]]
        return {"genuine": stats(p), "impostor": stats(n),
                "correct_top1": sum(r["predicted"] == r["label"] for r in rows),
                "queries": len(rows),
                "false_accepts": sum(v >= threshold for v in n),
                "false_rejects": sum(v < threshold for v in p)}
    pairwise = {}
    for a, (_, va) in by_file.items():
        pairwise[a] = {}
        for b, (_, vb) in by_file.items():
            pairwise[a][b] = (stats([score(x,y) for i,x in enumerate(va)
                                   for j,y in enumerate(vb) if i < j])
                             if a == b else stats([score(x,y) for x in va for y in vb]))
    return {"chunk_seconds": seconds, "recordings": durations,
            "calibration": {"genuine": stats(pos), "impostor": stats(neg),
                            "exploratory_threshold": threshold},
            "heldout_all": summarize(rows),
            "heldout_independent_takes": summarize([r for r in rows if r["split"] == "independent take"]),
            "pairwise_chunks": pairwise, "query_scores": rows}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--recordings", required=True, type=Path)
    p.add_argument("--speaker-model", required=True, type=Path)
    p.add_argument("--vad-model", required=True, type=Path)
    p.add_argument("--output", required=True, type=Path)
    args = p.parse_args()
    files = sorted(args.recordings.glob("*.mp3"))
    if not files:
        raise SystemExit("No recordings")
    config = sherpa.SpeakerEmbeddingExtractorConfig(
        model=str(args.speaker_model), num_threads=2, provider="cpu")
    assert config.validate()
    extractor = sherpa.SpeakerEmbeddingExtractor(config)
    result = {"sherpa_onnx": sherpa.__version__, "embedding_dim": extractor.dim,
              "model_sha256": sha(args.speaker_model), "vad_sha256": sha(args.vad_model),
              "runs": [evaluate(files, [f.name.split("-")[0] for f in files],
                                seconds, extractor, args.vad_model) for seconds in (3, 5, 8)]}
    args.output.write_text(json.dumps(result, indent=2)+"\n")


if __name__ == "__main__":
    main()
