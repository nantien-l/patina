#!/bin/sh
# 量每段音檔的響度（EBU R128 integrated loudness），寫成 patina/Audio/Loudness.swift。
# 換了音檔或加了新片段後重跑一次：sh scripts/measure-loudness.sh（需要 ffmpeg）。
set -eu
cd "$(dirname "$0")/.."
OUT=patina/Audio/Loudness.swift
{
  echo "// 由 scripts/measure-loudness.sh 產生，不要手改。"
  echo "import Foundation"
  echo ""
  echo "extension Loudness {"
  echo "    /// 每段音檔量到的響度（LUFS）和最高峰值（dBTP）。"
  echo "    static let measured: [String: (lufs: Double, peak: Double)] = ["
  for f in patina/Clips/*.m4a; do
    name=$(basename "$f")
    ffmpeg -nostats -hide_banner -i "$f" -af ebur128=peak=true -f null - 2>&1 |
      awk -v n="$name" '/Integrated loudness/{f=1} f&&/I:/{i=$2} /True peak/{p=1} p&&/Peak:/{pk=$2} END{printf "        \"%s\": (%s, %s),\n", n, i, pk}'
  done
  echo "    ]"
  echo "}"
} > "$OUT"
echo "wrote $OUT"
