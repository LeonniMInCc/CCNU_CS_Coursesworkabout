#!/bin/bash
# 星桥研发课程 · 回滚
# 用法: rd-rollback.sh [目标版本]。缺省回滚到上一版本（按 mtime 排序的 releases 前一个）
set -euo pipefail
MOUNT=/srv/web_data
RELEASES="$MOUNT/site/releases"
LOCK=/opt/rd-course/state/release.lock
cur=$(readlink -f "$MOUNT/site/current")
curname=$(basename "$cur")

exec 9>"$LOCK"
if ! flock -n 9; then echo "another release/rollback in progress" >&2; exit 1; fi

target=${1:-}
if [ -z "$target" ]; then
  target=$(ls -1dt "$RELEASES"/*/ | xargs -n1 basename | awk -v c="$curname" '$0!=c{print; exit}')
fi
[ -n "$target" ] || { echo "no rollback target" >&2; exit 2; }
[ -d "$RELEASES/$target" ] || { echo "target version not found: $target" >&2; exit 2; }
[ "$target" != "$curname" ] || { echo "already on $target" >&2; exit 0; }

tmp="$MOUNT/site/.current.new.$$"
ln -sfn "releases/$target" "$tmp"
mv -Tf "$tmp" "$MOUNT/site/current"

ok=1
curl -sS --max-time 5 -H 'Host: rd-course.local' http://127.0.0.1:8080/release.json \
  | grep -q "\"version\"[[:space:]]*:[[:space:]]*\"$target\"" || ok=0
if [ "$ok" -ne 1 ]; then
  echo "$(date -Is) rollback verify failed, restoring $curname" >&2
  ln -sfn "releases/$curname" "$tmp"; mv -Tf "$tmp" "$MOUNT/site/current"
  exit 3
fi
echo "$(date -Is) ROLLBACK OK $curname -> $target"
echo "$(date -Is) rollback $curname -> $target" >> /opt/rd-course/state/release.log
exit 0
