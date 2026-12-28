#!/usr/bin/env bash
set -euo pipefail
flutter --no-version-check --suppress-analytics test --no-pub --dart-define=STORYLEAF_CAPTURE=true --update-goldens test/curl_capture_test.dart
# Frames are captured from actual Flutter pointer gestures, not drawn composites.
ffmpeg -y -framerate 12 -i test/capture/frame_%03d.png -c:v libx264 -pix_fmt yuv420p -crf 20 docs/curl-demonstration.mp4
# The rest of the demonstration uses unchanged actual widget-test frames.
ffmpeg -y -loop 1 -t 1.5 -i test/goldens/library-tablet.png \
  -i docs/curl-demonstration.mp4 -loop 1 -t 1.5 -i test/goldens/demo-listening.png \
  -loop 1 -t 2 -i test/goldens/demo-goal-overlay.png \
  -loop 1 -t 2 -i test/goldens/demo-goal-complete.png \
  -loop 1 -t 2 -i test/goldens/parent-dashboard.png \
  -filter_complex '[0:v]fps=12,format=yuv420p,setsar=1[v0];[1:v]fps=12,format=yuv420p,setsar=1[v1];[2:v]fps=12,format=yuv420p,setsar=1[v2];[3:v]fps=12,format=yuv420p,setsar=1[v3];[4:v]fps=12,format=yuv420p,setsar=1[v4];[5:v]fps=12,format=yuv420p,setsar=1[v5];[v0][v1][v2][v3][v4][v5]concat=n=6:v=1:a=0[v]' \
  -map '[v]' -c:v libx264 -preset fast -crf 21 -movflags +faststart docs/storyleaf-demo.mp4
