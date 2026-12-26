#!/usr/bin/env bash
# 사용법: post.sh check  (게시 없이 점검)
#         post.sh post   (다음 세트 1개 게시)
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-check}"
IG_ID="17841412083200989"
IG_USER="inthegym__official"
QUEUE=data/queue.json
POSTED=data/posted.json
WAIT="${POLL_SECONDS:-60}"

PAUSED=data/paused.txt
# data/hold.txt가 있으면 모든 게시를 멈춥니다. 다시 시작하려면 그 파일을 지웁니다.
[ ! -f data/hold.txt ] || { echo "보류 중: $(cat data/hold.txt)"; exit 1; }
# 인스타가 게시를 거부하면 예약 게시를 하루 멈춥니다. 다음 게시가 성공하면 풀립니다.
ERRF=$(mktemp)
halt() { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $* $(tail -1 "$ERRF" 2>/dev/null)" > "$PAUSED"; die "$* 예약 게시를 하루 멈춥니다."; }
die() { echo "중단: $*" >&2; exit 1; }
[ -n "${IG_TOKEN:-}" ] || die "토큰이 없습니다. 저장소 Secrets에 IG_TOKEN_INTHEGYM을 넣어주세요."
[ -n "${IMAGE_BASE:-}" ] || die "IMAGE_BASE가 없습니다."

if [ "${SCHEDULED:-false}" = "true" ] && [ -f "$PAUSED" ]; then
  since=$(jq -Rrn '[inputs][0] | split(" ")[0] | fromdate | (now - .) | floor' "$PAUSED")
  # 하루 게시 한도(2207069)에 걸린 것이면 3시간 뒤, 그 밖의 거부는 하루 뒤 다시 시도
  rest=86400; if grep -q 2207069 "$PAUSED"; then rest=10800; fi
  if [ "$since" -lt "$rest" ]; then echo "멈춤 상태라 게시하지 않습니다: $(cat "$PAUSED")"; exit 0; fi
  echo "쉬는 시간이 지나 다시 시도합니다."
fi

# 예약 게시는 최근 24시간 동안 58개까지만 (인스타가 60개쯤에서 거부함)
if [ "${SCHEDULED:-false}" = "true" ]; then
  today=$(jq '(now - 86400) as $s | map(select((.posted_at | fromdate) > $s)) | length' "$POSTED")
  if [ "$today" -ge 58 ]; then echo "최근 24시간에 ${today}개를 올려서 쉽니다."; exit 0; fi
fi

# 토큰 종류에 따라 주소가 다릅니다.
case "$IG_TOKEN" in
  EAA*) HOST="https://graph.facebook.com" ;;
  *)    HOST="https://graph.instagram.com" ;;
esac
API="${API_BASE:-$HOST}/v27.0"

# 응답에 error가 있으면 메시지만 출력하고 실패합니다.
call() {
  local out
  out=$(curl -sS --max-time 60 "$@" --data-urlencode "access_token=$IG_TOKEN") || return 1
  if ! jq -e 'type=="object" and (has("error")|not)' >/dev/null 2>&1 <<<"$out"; then
    echo "API 오류: $(jq -r '.error | "\(.message) (code \(.code))"' 2>/dev/null <<<"$out" || echo '알 수 없는 응답')" >&2
    # 이유를 기록에 남김 (토큰처럼 보이는 글자는 가림)
    jq -r '.error | "[\(.message) / \(.error_user_msg // "") / code \(.code) sub \(.error_subcode // "")]"' 2>/dev/null <<<"$out" | tr '\n' ' ' | sed -E 's/(EAA|IG)[A-Za-z0-9]{20,}/***/g' > "$ERRF" || true
    return 1
  fi
  printf '%s' "$out"
}

# 1. 토큰이 정말 인더짐 계정 것인지 확인
me=$(call -G "$API/$IG_ID" --data-urlencode "fields=username") || die "계정을 조회하지 못했습니다."
name=$(jq -r '.username // ""' <<<"$me")
[ "$name" = "$IG_USER" ] || die "다른 계정입니다: $name"
echo "계정 확인: @$name"

# 2. 피드 전체 캡션을 읽어 중복을 막음. 읽지 못하면 게시하지 않음
FEED=$(mktemp); LIST=$(mktemp); trap 'rm -f "$FEED" "$FEED.n" "$LIST"' EXIT
after=""; pages=0
while :; do
  if [ -n "$after" ]; then
    page=$(call -G "$API/$IG_ID/media" --data-urlencode "fields=caption,timestamp,permalink" --data-urlencode "limit=25" --data-urlencode "after=$after") || die "피드를 읽지 못했습니다."
  else
    page=$(call -G "$API/$IG_ID/media" --data-urlencode "fields=caption,timestamp,permalink" --data-urlencode "limit=25") || die "피드를 읽지 못했습니다."
  fi
  jq -r '.data[] | .caption // ""' <<<"$page" >> "$FEED"
  jq -r '.data[] | "\((.timestamp // "")[0:10]) \(.permalink // "") \((.caption // "(캡션 없음)") | gsub("\\s+"; " ") | .[0:110])"' <<<"$page" >> "$LIST"
  pages=$((pages + 1))
  jq -e '.paging.next' >/dev/null <<<"$page" || break
  after=$(jq -r '.paging.cursors.after // ""' <<<"$page")
  [ -n "$after" ] || break
  [ "$pages" -lt 100 ] || die "피드가 너무 깁니다."
done
# 따옴표 모양과 띄어쓰기가 달라도 같은 제품으로 봅니다.
norm() { sed -e "s/[[:space:]]//g" -e "s/‘/'/g" -e "s/’/'/g"; }
norm < "$FEED" > "$FEED.n"
on_feed() { grep -qF "'$(printf '%s' "$1" | norm)'" "$FEED.n"; }

# 3. 다음 세트 고르기
next_id=""; next_name=""; left=0; dup=0
# repost가 true면 수정본이라 피드에 같은 제품이 있어도 올림
while IFS=$'\t' read -r id again nm; do
  if [ "$again" != "true" ] && on_feed "$nm"; then dup=$((dup + 1)); continue; fi
  left=$((left + 1))
  if [ -z "$next_id" ]; then next_id="$id"; next_name="$nm"; fi
done < <(jq -r --slurpfile p "$POSTED" '($p[0] | map(.id)) as $done | .[] | select(.id as $i | $done | index($i) | not) | [.id, (.repost // false), .name] | @tsv' "$QUEUE")

echo "남은 세트: ${left}개 (피드에 이미 있어 건너뜀: ${dup}개)"
if [ -z "$next_id" ]; then echo "올릴 세트가 없습니다."; exit 0; fi
echo "다음 세트: $next_id $next_name"

dir="posts/$next_id"
[ -s "$dir/caption.txt" ] || die "캡션이 없습니다: $dir"
cards=0; while [ -s "$dir/$((cards + 1)).jpg" ]; do cards=$((cards + 1)); done
[ "$cards" -ge 2 ] && [ "$cards" -le 10 ] || die "이미지 수가 맞지 않습니다: $dir ${cards}장"
for n in $(seq 1 "$cards"); do
  curl -fsS --max-time 60 -o /dev/null "$IMAGE_BASE/$dir/$n.jpg" || die "이미지 주소가 열리지 않습니다: $dir/$n.jpg"
done
echo "이미지 ${cards}장 공개 주소 확인"

if [ "$MODE" != "post" ]; then
  echo "--- 피드 전체 $(wc -l < "$LIST" | tr -d ' ')개"; cat "$LIST"; echo "---"
  found=0; total=0
  while IFS= read -r nm; do total=$((total + 1)); if on_feed "$nm"; then found=$((found + 1)); fi; done < <(jq -r '.[]' data/already_on_feed.json)
  echo "중복 판별 시험: 이미 올라간 ${total}개 중 ${found}개를 찾음"
  [ "$found" -eq "$total" ] || echo "주의: 일부를 찾지 못했습니다. 자동 게시를 켜기 전에 확인하세요."
  echo "점검만 했습니다. 게시하지 않았습니다."
  exit 0
fi

# 4. 게시
# 인스타 하루 게시 한도를 먼저 확인하고, 다 썼으면 시도하지 않음
if lim=$(call -G "$API/$IG_ID/content_publishing_limit" --data-urlencode "fields=quota_usage,config" 2>/dev/null); then
  used=$(jq -r '.data[0].quota_usage // 0' <<<"$lim"); total=$(jq -r '.data[0].config.quota_total // 0' <<<"$lim")
  echo "인스타 24시간 한도: ${used}/${total}"
  if [ "$total" -gt 0 ] && [ "$used" -ge "$total" ]; then : > "$ERRF"; halt "인스타 24시간 한도를 다 썼습니다 (${used}/${total})."; fi
fi
children=""
for n in $(seq 1 "$cards"); do
  r=$(call -X POST "$API/$IG_ID/media" --data-urlencode "image_url=$IMAGE_BASE/$dir/$n.jpg" --data-urlencode "is_carousel_item=true") || halt "${n}번 이미지 등록 실패"
  children="$children${children:+,}$(jq -er '.id' <<<"$r")"
done
r=$(call -X POST "$API/$IG_ID/media" --data-urlencode "media_type=CAROUSEL" --data-urlencode "children=$children" --data-urlencode "caption@$dir/caption.txt") || halt "게시물 준비 실패"
box=$(jq -er '.id' <<<"$r")

state=""
for _ in 1 2 3 4 5 6; do
  r=$(call -G "$API/$box" --data-urlencode "fields=status_code") || die "상태 확인 실패"
  state=$(jq -r '.status_code // ""' <<<"$r")
  case "$state" in
    FINISHED) break ;;
    ERROR|EXPIRED) halt "인스타가 게시물을 처리하지 못했습니다: $state" ;;
  esac
  sleep "$WAIT"
done
[ "$state" = "FINISHED" ] || die "처리 시간이 너무 깁니다: $state"

r=$(call -X POST "$API/$IG_ID/media_publish" --data-urlencode "creation_id=$box") || halt "게시 실패. 다시 실행하면 피드를 먼저 확인합니다."
media=$(jq -er '.id' <<<"$r")
link=$(call -G "$API/$media" --data-urlencode "fields=permalink" | jq -r '.permalink // ""') || link=""

tmp=$(mktemp)
jq --arg id "$next_id" --arg name "$next_name" --arg media "$media" --arg link "$link" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + [{id:$id,name:$name,media_id:$media,link:$link,posted_at:$at}]' "$POSTED" > "$tmp"
mv "$tmp" "$POSTED"
rm -f "$PAUSED"
echo "게시 완료: $next_id $next_name $link"
