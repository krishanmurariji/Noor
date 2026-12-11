#!/usr/bin/env bash
# Renders the cinematic promo in four frame shapes for a responsive site and
# encodes each as MP4 (H.264, every browser) and WebM (VP9, smaller), plus a
# poster image to show before the video loads.
#   tool/promo/build_web.sh <screens dir> <art dir> <work dir> <out dir> [name]
# Files are <name>-<layout>.mp4/.webm/-poster.jpg; name defaults to noor-promo.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SHOTS=$1 ART=$2 WORK=$3 OUT=$4 NAME=${5:-noor-promo}
mkdir -p "$OUT"
declare -A RATE=([portrait]=3500k [tall]=3000k [square]=2500k [landscape]=3500k)
for L in portrait tall square landscape; do
  D="$WORK/${NAME}_$L"
  LAYOUT=$L GRAIN=3 JOBS=${JOBS:-4} python3 "$REPO/tool/promo/render3.py" "$REPO" "$SHOTS" "$ART" "$D" >/dev/null
  F="$D/frames/f_%05d.png"
  ( cd "$D"
    ffmpeg -y -loglevel error -framerate 30 -i "$F" -c:v libx264 -preset slow -b:v ${RATE[$L]} \
      -pix_fmt yuv420p -pass 1 -an -f mp4 /dev/null
    ffmpeg -y -loglevel error -framerate 30 -i "$F" -i "$D/music.wav" -c:v libx264 -preset slow \
      -b:v ${RATE[$L]} -pix_fmt yuv420p -pass 2 -c:a aac -b:a 160k -shortest -movflags +faststart \
      "$OUT/$NAME-$L.mp4" )
  ffmpeg -y -loglevel error -framerate 30 -i "$F" -i "$D/music.wav" -c:v libvpx-vp9 -crf 36 -b:v 0 \
    -row-mt 1 -deadline good -cpu-used 4 -pix_fmt yuv420p -c:a libopus -b:a 128k -shortest \
    "$OUT/$NAME-$L.webm"
  ffmpeg -y -loglevel error -i "$D/frames/f_00195.png" -q:v 3 "$OUT/$NAME-$L-poster.jpg"
  echo "done $L"
done
