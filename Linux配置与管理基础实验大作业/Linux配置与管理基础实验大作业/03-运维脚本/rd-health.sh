#!/bin/bash
# 星桥研发课程 · 定时巡检
# 检查：业务卷挂载、容量阈值、服务状态、本机 HTTP 版本、备份时效
set -uo pipefail
MOUNT=/srv/web_data
THRESH=${RD_HEALTH_THRESH:-85}          # 容量告警阈值 %
BACKUP_MAX_AGE=${RD_BACKUP_MAX_AGE:-93600}  # 备份最大时效 26h
STATE=/opt/rd-course/state
mkdir -p "$STATE"
rc=0
warn=0

log(){ printf '%s %s\n' "$(date -Is)" "$*"; }
bad(){ log "ALERT: $*"; warn=1; }

# 1) 挂载
if findmnt -n "$MOUNT" >/dev/null 2>&1; then
  log "OK mount $MOUNT -> $(findmnt -no SOURCE,FSTYPE "$MOUNT")"
else
  bad "业务卷未挂载: $MOUNT"; rc=1
fi

# 2) 容量
if findmnt -n "$MOUNT" >/dev/null 2>&1; then
  used=$(df -P "$MOUNT" | awk 'NR==2{gsub("%","",$5);print $5}')
  avail=$(df -Ph "$MOUNT" | awk 'NR==2{print $4}')
  log "disk ${used}% used, ${avail} avail, threshold ${THRESH}%"
  [ "$used" -ge "$THRESH" ] && bad "容量超阈值: ${used}% >= ${THRESH}%"
fi

# 3) 服务
for s in httpd smb wg-quick@wg0; do
  if systemctl is-active --quiet "$s"; then
    log "OK service $s active"
  else
    bad "服务未运行: $s"
  fi
done

# 4) 本机 HTTP 版本
ver=$(curl -sS --max-time 5 -H 'Host: rd-course.local' http://127.0.0.1:8080/release.json 2>/dev/null \
      | tr -d '\n' | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
if [ -n "$ver" ]; then
  log "OK http release version=$ver"
else
  bad "本机 HTTP 版本读取失败"
fi

# 5) 备份时效
latest=$(ls -1t /opt/rd-course/backup/rd-backup-*.tar.gz 2>/dev/null | head -1)
if [ -n "$latest" ]; then
  age=$(( $(date +%s) - $(stat -c %Y "$latest") ))
  log "backup latest=$(basename "$latest") age=${age}s"
  [ "$age" -gt "$BACKUP_MAX_AGE" ] && bad "备份过期: ${age}s > ${BACKUP_MAX_AGE}s"
else
  bad "未发现备份文件"
fi

log "RESULT warn=$warn rc=$rc"
exit "$warn"
