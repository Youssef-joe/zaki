#!/bin/bash
# Renders build/zaki-film.mp4 with the app's own character code. Needs ffmpeg, and python3 with numpy.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/film; mkdir -p "$OUT"
Z=Sources/Zaki
swiftc -O -swift-version 5 -parse-as-library -o "$OUT/film" video/Film.swift $Z/{Acts,AppModel,Brain,Character,Voice}.swift
python3 video/score.py "$OUT/score.wav"
scene() {
  "$OUT/film" "$1" | ffmpeg -v error -y -f rawvideo -pix_fmt bgr0 -s 1920x1080 -r 60 -i - \
    -vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p -c:v libx264 -preset fast -crf 16 -threads 3 \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 "$OUT/$1.mp4"
}
for group in "0 1 2" "3 4 5" "6 7 8 9"; do
  jobs=()
  for i in $group; do scene "$i" & jobs+=($!); done
  for j in "${jobs[@]}"; do wait "$j"; done
done
for i in $(seq 0 9); do echo "file '$i.mp4'"; done > "$OUT/list.txt"
ffmpeg -v error -y -f concat -safe 0 -i "$OUT/list.txt" -i "$OUT/score.wav" -c:v copy -af loudnorm=I=-15:TP=-1.2 -ar 48000 \
  -c:a aac -b:a 224k -shortest -movflags +faststart build/zaki-film.mp4
echo "Made $PWD/build/zaki-film.mp4"
