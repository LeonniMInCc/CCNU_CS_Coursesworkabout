#!/bin/bash
# 星桥研发课程 · 定时备份
# 备份当前发布版本、关键配置模板、属主与 ACL，校验后原子提交；互斥锁防并发
set -euo pipefail
MOUNT=/srv/web_data
DEST=/opt/rd-course/backup
TMPROOT=/opt/rd-course/state
LOCK=/opt/rd-course/state/backup.lock
KEEP=7
mkdir -p "$DEST" "$TMPROOT"

exec 9>"$LOCK"
if ! flock -n 9; then echo "$(date -Is) another backup running, skip" >&2; exit 0; fi

ts=$(date +%Y%m%d_%H%M%S)
work=$(mktemp -d "$TMPROOT/bk.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/payload"

cur=$(readlink -f "$MOUNT/site/current")
curname=$(basename "$cur")
echo "$(date -Is) backup source=$cur" >&2

# 1) 站点文件（不跟随符号链接）
tar -cpf "$work/payload/site.tar" -C "$MOUNT/site/releases" "$curname"
# 2) 配置模板
mkdir -p "$work/payload/config"
cp -a /etc/httpd/conf.d/rd-course.conf "$work/payload/config/" 2>/dev/null || true
cp -a /etc/httpd/conf/httpd.conf "$work/payload/config/httpd.conf" 2>/dev/null || true
cp -a /etc/samba/smb.conf "$work/payload/config/smb.conf" 2>/dev/null || true
cp -a /etc/wireguard/wg0.conf "$work/payload/config/wg0.conf.redacted" 2>/dev/null || \
  sed 's/^PrivateKey.*/PrivateKey = <redacted>/' /etc/wireguard/wg0.conf > "$work/payload/config/wg0.conf.redacted"
sed -i 's/^PrivateKey.*/PrivateKey = <redacted>/' "$work/payload/config/wg0.conf.redacted" 2>/dev/null || true
# 3) 属主与 ACL 清单
{
  echo "# stat: $MOUNT/site/releases/$curname"
  find "$MOUNT/site/releases/$curname" -printf '%m %u:%g %p\n' | sort
  echo
  echo "# getfacl: $MOUNT/workspace"
  getfacl -R -p "$MOUNT/workspace" 2>/dev/null
} > "$work/payload/ownership-acl.txt"

echo "current_version=$curname" > "$work/payload/MANIFEST.txt"
date -Is >> "$work/payload/MANIFEST.txt"
find "$work/payload" -type f -printf '%s %p\n' | sort >> "$work/payload/MANIFEST.txt"
( cd "$work/payload" && sha256sum $(find . -type f | sort) > SHA256SUMS )

# 校验后原子提交到同文件系统
tar -cpzf "$work/rd-backup-$ts.tar.gz" -C "$work" payload
tar -tzf "$work/rd-backup-$ts.tar.gz" >/dev/null
mv -f "$work/rd-backup-$ts.tar.gz" "$DEST/rd-backup-$ts.tar.gz"
sha256sum "$DEST/rd-backup-$ts.tar.gz" > "$DEST/rd-backup-$ts.tar.gz.sha256"
echo "$(date -Is) backup ok: $DEST/rd-backup-$ts.tar.gz size=$(stat -c %s "$DEST/rd-backup-$ts.tar.gz")" >&2

# 保留最近 N 份
ls -1t "$DEST"/rd-backup-*.tar.gz 2>/dev/null | tail -n +$((KEEP+1)) | while read -r f; do
  rm -f "$f" "$f.sha256"; echo "$(date -Is) pruned $f" >&2
done
exit 0
