#!/usr/bin/env bash
# 예약 실행 때 올릴 개수를 출력합니다.
# 대표님 지시(2026-12-26): 매일 50개 이상 올리기.
# 한국 시간 07:30이 지나면 최근 24시간 58개에서 남은 만큼(한 번에 최대 30개) 올립니다.
set -euo pipefail
cd "$(dirname "$0")/.."
# data/auto-off.txt가 있으면 예약 업로드를 하지 않습니다.
if [ -f data/auto-off.txt ]; then echo 0; exit 0; fi
jq -n --argjson now "${NOW:-$(date +%s)}" --slurpfile p data/posted.json '
  (($now + 32400) % 86400 / 60 | floor) as $min
  | ($p[0] | map(select((.posted_at | fromdate) > $now - 86400)) | length) as $done
  | if $min < 450 then 0 else ([0, ([30, 58 - $done] | min)] | max) end'
