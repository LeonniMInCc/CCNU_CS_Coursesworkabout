#!/bin/bash
# 回滚后复核：对照 /root/rd_delivery/evidence 基线
OUT=/root/rd_delivery/evidence/99-verify-after-rollback.txt
{
echo "## $(date -Is) 回滚后复核"
echo "### 1) 失败单元"; systemctl --failed --no-pager
echo; echo "### 2) 监听端口（应与基线一致）"; ss -lntup
echo; echo "### 3) 课程残留进程/单元"
for s in httpd smb nmb wg-quick@wg0 rd-health.timer rd-backup.timer rd-lab-loop; do
  printf '%-20s ' "$s"; systemctl is-active "$s" 2>/dev/null
done
echo; echo "### 4) 挂载与 LVM"
findmnt -no SOURCE,TARGET,FSTYPE /srv/web_data 2>&1 || echo "(/srv/web_data 未挂载 ✓)"
vgs 2>&1; lvs 2>&1; losetup -a 2>&1; grep -c web_data /etc/fstab 2>/dev/null || echo "fstab 无 web_data 行 ✓"
echo; echo "### 5) 账户"
for u in dev01 dev02 reader01 outsider01; do printf '%-12s ' "$u"; getent passwd "$u" >/dev/null && echo "仍存在 ✗" || echo "已删除 ✓"; done
getent group rddev rdread >/dev/null && echo "组仍存在 ✗" || echo "组已删除 ✓"
echo; echo "### 6) nginx 与现有站点"
/www/server/nginx/sbin/nginx -t 2>&1
ls /www/server/panel/vhost/nginx/*.conf
curl -sS --max-time 5 -o /dev/null -w 'existing-150 static404=%{http_code}\n' -H 'Host: 203.0.113.10' http://127.0.0.1/static-nonexist 2>&1
echo; echo "### 7) 防火墙（应与基线一致：无 51820/445）"
firewall-cmd --zone=public --list-ports 2>&1
echo; echo "### 8) 管理入口"
ss -lntp | grep -E ':5246|:10118'
echo; echo "### 9) 剩余软件包检查"
rpm -q httpd-core samba wireguard-tools 2>&1
} > "$OUT" 2>&1
cat "$OUT"
