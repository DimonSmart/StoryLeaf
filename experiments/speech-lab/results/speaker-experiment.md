# Voice-sample discrimination (local CPU)

Experiment on the five recordings in main at dd272bea30d7a7af4a992bfec2dc23b64454388a. Group labels are filename prefixes, not verified identities. Mike-01/02 were supplied as takes of the same voice; Vika-01/02 are presumed matching labels, and Tanya has only one take. We measure agreement with these labels, not identity verification.

## Setup and reproduction

Requires Python 3.12, ffmpeg, and two local public model files. Sherpa-ONNX 2.0.4 (Apache-2.0 runtime); WeSpeaker EN VoxCeleb ResNet34, 256-dimensional embeddings, approximately 25.3 MiB, from [the Sherpa model release](https://github.com/k2-fsa/sherpa-onnx/releases/tag/speaker-recongition-models). WeSpeaker's [upstream model documentation](https://github.com/wenet-e2e/wespeaker/blob/master/docs/pretrained.md) states that VoxCeleb weights follow CC BY 4.0. Silero VAD is [MIT licensed upstream](https://github.com/snakers4/silero-vad). Model weights are not bundled. Inference is local and no recording or raw embedding goes to external services.

```bash
cd experiments/speech-lab
python -m venv .speaker-venv
source .speaker-venv/bin/activate
pip install -r requirements-speaker.txt
curl -fL https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/wespeaker_en_voxceleb_resnet34.onnx -o /tmp/speaker.onnx
curl -fL https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx -o /tmp/vad.onnx
sha256sum /tmp/speaker.onnx /tmp/vad.onnx
python speaker_experiment.py --recordings recordings/tom-sawyer-en-001 --speaker-model /tmp/speaker.onnx --vad-model /tmp/vad.onnx --output results/speaker-experiment.json
```

Expected SHA256: encoder 6928c40c3b5c695352998c261cb6f2250c4e52a991e324c0f63c2e10fe7c31f8; VAD 9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6. ffmpeg decodes mono float32 at 16kHz. Silero masks inactivity; concatenate detected segments and split into nonoverlapping 3, 5 or 8 second voiced chunks; drop short remainder. The first half of the first sorted take per group is enrollment; its second half and all second takes are held out. No overlapping enrollment/query samples. Each reference is the normalized mean of enrollment vectors. Calibrate threshold only on enrollment with leave-one-chunk-out matching and competing reference scores: midpoint of minimum genuine and maximum impostor calibration similarity. Evaluate top-1 and threshold separately. Query rows in JSON contain scalar similarity only.

## Results

| Speech chunk | Correct held-out top-1 | Independent take02 | Exploratory threshold | False accept / negative | False reject / positive |
|---|---:|---:|---:|---:|---:|
| 3 sec | 87/87 | 48/48 | 0.602 | 1/174 | 3/87 |
| 5 sec | 52/52 | 29/29 | 0.656 | 0/104 | 0/52 |
| 8 sec | 31/31 | 17/17 | 0.712 | 0/62 | 0/31 |

5-second chunks: held-out similarities to own enrollment centroid range 0.685–0.890 (mean 0.792); competing centroids 0.060–0.609 (mean 0.323). On independent take02 queries only, genuine min 0.685 and impostor max 0.609. The matrix below instead averages all chunk-pair cosines; diagonal is across distinct chunks in that file (no self comparison). Thus it is not a centroid-threshold matrix.

| File label | M01 | M02 | T01 | V01 | V02 |
|---|---:|---:|---:|---:|---:|
| M01 | .666 | .622 | .155 | .449 | .450 |
| M02 | .622 | .709 | .153 | .393 | .412 |
| T01 | .155 | .153 | .721 | .196 | .217 |
| V01 | .449 | .393 | .196 | .737 | .733 |
| V02 | .450 | .412 | .217 | .733 | .745 |

The five input durations are 101.5, 100.0, 81.6, 85.0 and 73.3 seconds; VAD retained about 95.2, 86.4, 71.9, 63.7 and 61.0 seconds respectively. Raw per-query scores, full matrix statistics, recording checksums and calibration details are in [JSON](speaker-experiment.json).

## Interpretation

Five voiced seconds with multiple enrollment chunks gives a useful separation in this fixture; three seconds has threshold errors despite perfect closed-set argmax. Prefer a short voiced buffer (5–8 seconds), an explicit unknown state rather than a forced match, and calibrated reference profiles. Do not ship the exploratory threshold as a universal decision rule. These are five takes, three filename groups, likely similar reading text, not independent speakers/conditions; Tanya has no separate recording, different microphones/noise/days/unknown speakers were not tested, and chunk counts are not independent subject counts. A separate validation dataset is required to estimate real false accept/reject rates. No production ASR code or product intents changed.
