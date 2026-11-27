#!/bin/bash
# 星桥研发课程 · 审核发布
# 从 workspace/frontend/<RELEASE_ID>/ 收件到私有候选区，校验必需文件，生成清单与摘要，
# 审核通过后原子切换 site/current -> site/releases/<VERSION>
set -euo pipefail
MOUNT=/srv/web_data
WORKSPACE="$MOUNT/workspace"
CAND_ROOT=/opt/rd-course/candidates
LOCK=/opt/rd-course/state/release.lock
RELEASE_ID=${1:?usage: rd-release.sh <RELEASE_ID> <VERSION>}
VERSION=${2:?usage: rd-release.sh <RELEASE_ID> <VERSION>}
SRC="$WORKSPACE/frontend/$RELEASE_ID"
RELEASES="$MOUNT/site/releases"
CAND="$CAND_ROOT/${RELEASE_ID}_${VERSION}_$(date +%Y%m%d_%H%M%S)"

mkdir -p "$CAND_ROOT" /opt/rd-course/state
exec 9>"$LOCK"
if ! flock -n 9; then echo "another release/rollback in progress" >&2; exit 1; fi

log(){ printf '%s %s\n' "$(date -Is)" "$*"; }
fail(){ log "REJECT: $*"; echo "REJECT: $*" >&2; exit 2; }

[ -d "$SRC" ] || fail "提交目录不存在: $SRC"

# 收件：不跟随符号链接，仅收普通文件
mkdir -p "$CAND"
if find "$SRC" -type l | grep -q .; then fail "候选含符号链接"; fi
if find "$SRC" -type f -name '.*' | grep -q .; then fail "候选含隐藏文件"; fi
if find "$SRC" -type f \( -name '*.bak' -o -name '*.sql' -o -name '*.env' -o -name '*.sh' \) | grep -q .; then
  fail "候选含禁止类型文件"
fi
# 大小限制：单文件 <= 2MB，总量 <= 20MB
if find "$SRC" -type f -size +2M | grep -q .; then fail "单文件超过 2MB"; fi
tot=$(du -sb "$SRC" | awk '{print $1}'); [ "$tot" -le 20971520 ] || fail "候选总量超过 20MB"

cp -a "$SRC/." "$CAND/" || fail "复制失败"

# 必需文件与版本数据
[ -f "$CAND/index.html" ] || fail "缺少必需文件 index.html"
grep -q '<html' "$CAND/index.html" || fail "index.html 不是有效 HTML"
[ -f "$CAND/release.json" ] || fail "缺少 release.json"
grep -q "\"version\"[[:space:]]*:[[:space:]]*\"$VERSION\"" "$CAND/release.json" || fail "release.json 版本与 $VERSION 不一致"
grep -q "\"release_id\"[[:space:]]*:[[:space:]]*\"$RELEASE_ID\"" "$CAND/release.json" || fail "release.json 发布单与 $RELEASE_ID 不一致"

# 清单与摘要
( cd "$CAND" && find . -type f | sort | xargs sha256sum > SHA256SUMS )
digest=$(sha256sum "$CAND/SHA256SUMS" | awk '{print $1}')
log "candidate=$CAND digest=$digest files=$(wc -l < "$CAND/SHA256SUMS")"

# 发布到受保护发布区
[ -e "$RELEASES/$VERSION" ] && fail "版本目录已存在: $VERSION"
cp -a "$CAND" "$RELEASES/$VERSION"
rm -f "$RELEASES/$VERSION/SHA256SUMS"
chmod -R a+rX "$RELEASES/$VERSION"

prev=$(readlink "$MOUNT/site/current" 2>/dev/null || echo none)
# 原子切换：同文件系统内建临时链接后 rename
tmp="$MOUNT/site/.current.new.$$"
ln -sfn "releases/$VERSION" "$tmp"
mv -Tf "$tmp" "$MOUNT/site/current"

# 切换后校验
ok=1
curl -sS --max-time 5 -H 'Host: rd-course.local' http://127.0.0.1:8080/index.html | grep -q '<html' || ok=0
curl -sS --max-time 5 -H 'Host: rd-course.local' http://127.0.0.1:8080/release.json | grep -q "\"version\"[[:space:]]*:[[:space:]]*\"$VERSION\"" || ok=0
if [ "$ok" -ne 1 ]; then
  log "verify failed, rollback pointer to $prev"
  ln -sfn "$prev" "$tmp"; mv -Tf "$tmp" "$MOUNT/site/current"
  exit 3
fi

log "RELEASE OK release=$RELEASE_ID version=$VERSION prev=$prev digest=$digest"
echo "$(date -Is) release $RELEASE_ID $VERSION digest=$digest prev=$prev" >> /opt/rd-course/state/release.log
exit 0
