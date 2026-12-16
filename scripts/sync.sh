#!/usr/bin/env bash
# 새 카드뉴스 세트를 찾아 대기 목록에 넣고 깃허브로 보냅니다. (맥에서 자동 실행)
set -euo pipefail
export LC_ALL=en_US.UTF-8
cd "$(dirname "$0")/.."
HOME_DIR="$HOME/.cardnews-upload"
REMOTE="${SYNC_REMOTE:-git@github.com:halwoaszx-sudo/cardnews-upload.git}"
say() { echo "$(date '+%Y-%m-%d %H:%M') $*"; }
die() { say "중단: $*"; exit 1; }

# 명령줄 도구가 없어도 되도록 GitHub Desktop에 들어 있는 git을 씁니다.
G=""
for app in "$HOME/Downloads/GitHub Desktop.app" "/Applications/GitHub Desktop.app" "$HOME/Applications/GitHub Desktop.app"; do
  if [ -x "$app/Contents/Resources/app/git/bin/git" ]; then G="$app/Contents/Resources/app/git"; break; fi
done
[ -n "$G" ] || die "GitHub Desktop을 찾지 못했습니다."
export GIT_EXEC_PATH="$G/libexec/git-core" PATH="$G/bin:$PATH" GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -i $HOME_DIR/deploy_key -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$HOME_DIR/known_hosts"

[ "$(git branch --show-current)" = "main" ] || die "main 브랜치가 아닙니다."
if [ -e .git/index.lock ] || [ -d .git/rebase-merge ] || [ -d .git/rebase-apply ]; then say "다른 작업 중이라 다음번에 합니다."; exit 0; fi

git pull -q --rebase --autostash origin main || { git rebase --abort 2>/dev/null || true; die "최신 기록을 받지 못했습니다."; }

out=$(ruby scripts/add_sets.rb) || die "새 세트 추가 실패: $out"
mkdir -p "$HOME_DIR"; { say "마지막 확인"; echo "$out"; } > "$HOME_DIR/last.txt"
git add posts data/queue.json
if ! git diff --cached --quiet; then
  git commit -q -m "새 카드뉴스 추가"
  grep '^추가' <<<"$out" | while IFS= read -r line; do say "$line"; done
fi

if [ -n "$(git log --oneline origin/main..HEAD)" ]; then
  git push -q "$REMOTE" HEAD:main || die "깃허브로 보내지 못했습니다. 다음번에 다시 시도합니다."
  git fetch -q origin main
  say "깃허브로 보냈습니다."
fi
