#!/bin/bash
# 星桥研发课程 · 全量撤场回滚（仅在用户确认"验收完成，可以回滚"后执行）
# 撤销本课程临时部署新增的一切，恢复到 2026-11-26 17:25 基线。
set -uo pipefail
BK=/root/rd_delivery/backup/orig
LOG=/root/rd_delivery/rollback.log
exec > >(tee -a "$LOG") 2>&1
echo "===== rollback start $(date -Is) ====="

step(){ echo; echo "--- $* ---"; }

step "1. 停用并删除 systemd 定时任务"
systemctl disable --now rd-health.timer rd-backup.timer 2>/dev/null
rm -f /etc/systemd/system/rd-health.service /etc/systemd/system/rd-health.timer \
      /etc/systemd/system/rd-backup.service /etc/systemd/system/rd-backup.timer

step "2. 停用 Samba 并还原配置、删除账号"
systemctl disable --now smb nmb 2>/dev/null
[ -f "$BK/smb.conf.orig" ] && cp -a "$BK/smb.conf.orig" /etc/samba/smb.conf
for u in dev01 dev02 reader01 outsider01; do
  smbpasswd -x "$u" 2>/dev/null
  pdbedit -x -u "$u" 2>/dev/null
  userdel "$u" 2>/dev/null && echo "userdel $u"
done
groupdel rddev 2>/dev/null; groupdel rdread 2>/dev/null
dnf remove -y samba samba-client 2>/dev/null | tail -3

step "3. 停用 WireGuard 并删除密钥"
systemctl disable --now wg-quick@wg0 2>/dev/null
rm -f /etc/wireguard/wg0.conf /etc/wireguard/server_private.key /etc/wireguard/server_public.key
dnf remove -y wireguard-tools 2>/dev/null | tail -3

step "4. 停用 Apache 课程后端并卸载"
systemctl disable --now httpd 2>/dev/null
rm -f /etc/httpd/conf.d/rd-course.conf
[ -f "$BK/httpd.conf.orig" ] && cp -a "$BK/httpd.conf.orig" /etc/httpd/conf/httpd.conf
rm -f /etc/systemd/system/httpd.service
dnf remove -y httpd-core httpd-tools httpd-filesystem 2>/dev/null | tail -3
rm -rf /var/log/httpd /run/httpd

step "5. 删除 nginx 课程反代 vhost"
rm -f /www/server/panel/vhost/nginx/rd-course.conf /www/wwwlogs/rd_course.log /www/wwwlogs/rd_course.error.log
/www/server/nginx/sbin/nginx -t && /www/server/nginx/sbin/nginx -s reload

step "6. 卸载课程卷、删除 LVM 与环回文件"
systemctl disable --now rd-lab-loop.service 2>/dev/null
rm -f /etc/systemd/system/rd-lab-loop.service
umount /srv/web_data 2>/dev/null
sed -i '\|/srv/web_data|d' /etc/fstab
lvremove -y vg_web/lv_web 2>/dev/null
vgremove -y vg_web 2>/dev/null
LOOP=$(losetup -j /root/rd_delivery/lab-storage/rd-disk.img 2>/dev/null | cut -d: -f1)
[ -n "$LOOP" ] && pvremove -y "$LOOP" 2>/dev/null && losetup -d "$LOOP"
rm -f /root/rd_delivery/lab-storage/rd-disk.img
rmdir /srv/web_data 2>/dev/null

step "7. 清理运维目录与工作产物（保留 evidence/report/backup 供报告）"
systemctl daemon-reload
rm -rf /opt/rd-course

echo; echo "===== rollback done $(date -Is) ====="
echo "请执行 verify-after-rollback 核对：服务、端口、挂载、站点、防火墙、管理入口"
