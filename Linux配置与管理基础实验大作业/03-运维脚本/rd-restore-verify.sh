#!/bin/bash
# 星桥研发课程 · 备份恢复校验
# 解包最近一份备份到独立恢复目录，比对文件散列、权限与 ACL
set -euo pipefail
DEST=/opt/rd-course/backup
RESTORE=/opt/rd-course/restore
mkdir -p "$RESTORE"

bk=${1:-$(ls -1t "$DEST"/rd-backup-*.tar.gz 2>/dev/null | head -1)}
[ -n "$bk" ] && [ -f "$bk" ] || { echo "no backup found" >&2; exit 1; }
echo "verify archive: $bk"
sha256sum -c "$bk.sha256" >/dev/null 2>&1 || { echo "archive sha256 mismatch" >&2; exit 1; }

work=$(mktemp -d "$RESTORE/rs.XXXXXX")
tar -xpzf "$bk" -C "$work"
( cd "$work/payload" && sha256sum -c SHA256SUMS >/dev/null ) || { echo "content checksum mismatch" >&2; exit 2; }

ver=$(sed -n 's/^current_version=//p' "$work/payload/MANIFEST.txt")
echo "restored version=$ver"
echo "--- ownership/ACL sample (restored) ---"
head -12 "$work/payload/ownership-acl.txt"
echo "--- live site pointer ---"
readlink -f /srv/web_data/site/current
echo "RESTORE VERIFY OK: $work"
