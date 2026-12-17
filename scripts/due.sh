#!/usr/bin/env bash
# 예약 실행 때 올릴 개수를 출력합니다.
# 한국 시간 07:30이 지나면 오늘 20개에서 남은 만큼 전부 올려 오전 10시 전에 끝냅니다.
set -euo pipefail
cd "$(dirname "$0")/.."
# data/auto-off.txt가 있으면 예약 업로드를 하지 않습니다.
if [ -f data/auto-off.txt ]; then echo 0; exit 0; fi
jq -n --argjson now "${NOW:-$(date +%s)}" --slurpfile p data/posted.json '
  def day: (. + 32400 | todate[0:10]);
  (($now + 32400) % 86400 / 60 | floor) as $min
  | ($p[0] | map(select((.posted_at | fromdate | day) == ($now | day))) | length) as $done
  | if $min < 450 then 0 else ([0, 20 - $done] | max) end'
