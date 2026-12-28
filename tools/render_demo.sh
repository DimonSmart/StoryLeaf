#!/usr/bin/env bash
set -euo pipefail
flutter test --dart-define=STORYLEAF_CAPTURE=true --update-goldens test/curl_capture_test.dart
# Frames are captured from actual Flutter pointer gestures, not drawn composites.
ffmpeg -y -framerate 12 -i test/capture/frame_%03d.png -c:v libx264 -pix_fmt yuv420p -crf 20 docs/curl-demonstration.mp4
