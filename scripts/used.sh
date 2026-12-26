#!/usr/bin/env bash
# 최근 24시간에 인스타에 등록한 이미지 묶음 수를 출력합니다.
# 인스타는 24시간에 400개쯤까지만 등록을 받아줍니다. 카드 7장짜리 한 세트는 8개(이미지 7 + 게시물 1)로 셉니다.
# 2026-12-25에는 416개, 12-26에는 408개를 등록한 뒤 거부됐습니다.
set -euo pipefail
cd "$(dirname "$0")/.."
sum=0
while read -r id; do
  n=0; while [ -s "posts/$id/$((n + 1)).jpg" ]; do n=$((n + 1)); done
  [ "$n" -gt 0 ] || n=7
  sum=$((sum + n + 1))
done < <(jq -r --argjson now "${NOW:-$(date +%s)}" '.[] | select((.posted_at | fromdate) > $now - 86400) | .id' data/posted.json)
echo "$sum"
