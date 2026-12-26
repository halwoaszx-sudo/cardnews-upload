#!/usr/bin/env bash
# 예약 실행 때 올릴 개수를 출력합니다.
# 대표님 지시(2026-12-26): 매일 50개씩 올리기.
# 한국 시간 07:30이 지나면 최근 24시간 등록 한도(400개, 7장짜리 50세트)에서 남은 만큼 올립니다. 한 번에 최대 30세트.
set -euo pipefail
cd "$(dirname "$0")/.."
# data/auto-off.txt가 있으면 예약 업로드를 하지 않습니다.
if [ -f data/auto-off.txt ]; then echo 0; exit 0; fi
now="${NOW:-$(date +%s)}"
min=$(( (now + 32400) % 86400 / 60 ))
if [ "$min" -lt 450 ]; then echo 0; exit 0; fi
left=$(( (400 - $(NOW=$now bash scripts/used.sh)) / 8 ))
if [ "$left" -lt 0 ]; then left=0; fi
if [ "$left" -gt 30 ]; then left=30; fi
echo "$left"
