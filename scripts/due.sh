#!/usr/bin/env bash
# 지금 올려야 할 개수를 출력합니다. 깃허브 예약이 늦거나 빠져도 밀린 만큼 따라잡습니다.
# 한국 시간 09:00~21:00 사이에 36분마다 1개씩, 하루 20개. 한 번에 최대 6개.
set -euo pipefail
cd "$(dirname "$0")/.."
jq -n --argjson now "${NOW:-$(date +%s)}" --slurpfile p data/posted.json '
  def day: (. + 32400 | todate[0:10]);
  (($now + 32400) % 86400 / 60 | floor) as $min
  | ($p[0] | map(select((.posted_at | fromdate | day) == ($now | day))) | length) as $done
  | (if $min < 540 then 0 else ([20, ((($min - 540) / 36 | floor) + 1)] | min) end) as $target
  | [0, ([6, $target - $done] | min)] | max'
