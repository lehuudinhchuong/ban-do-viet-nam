#!/bin/bash
# Trạm chuyển tiếp cuộc gọi cho máy chủ Immortal Rider. Chạy bằng root trên máy đã cài cai-dat.sh. Chạy lại cũng không hỏng.
# Không chứa mật khẩu: khoá được tạo ngay trên máy và không gửi đi đâu.
DOMAIN="${DOMAIN:-immortalrider.net}"; R="${R:-}"   # R chỉ dùng khi chạy thử
set -eu; export DEBIAN_FRONTEND=noninteractive
[ -n "$R" ] || [ "$(id -u)" = 0 ] || { echo "Cần chạy bằng root"; exit 1; }
[ -f "$R/opt/ir/mk" ] || { echo "Máy này chưa cài máy chủ Immortal Rider"; exit 1; }
if [ -z "$R" ]; then
  systemctl stop apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
  for i in 1 2 3 4 5; do apt-get update && apt-get install -y coturn && break; sleep 20; done; command -v turnserver >/dev/null || { echo "CHƯA CÀI ĐƯỢC, chạy lại giúp"; exit 1; }
fi
mkdir -p "$R/opt/ir" "$R/etc"; [ -s "$R/opt/ir/goi.khoa" ] || (umask 077; openssl rand -hex 32 > "$R/opt/ir/goi.khoa")
IP=""; [ -n "$R" ] || IP=$(ip -4 route get 1.1.1.1 | grep -oP 'src \K\S+')
(umask 077; cat > "$R/etc/turnserver.conf" <<C
listening-port=3478
${IP:+listening-ip=$IP}
${IP:+relay-ip=$IP}
min-port=49160
max-port=49659
fingerprint
use-auth-secret
static-auth-secret=$(cat "$R/opt/ir/goi.khoa")
realm=$DOMAIN
no-tls
no-dtls
no-cli
no-multicast-peers
no-software-attribute
stale-nonce=600
# mỗi đường gọi tối đa khoảng 1,2 Mbit/giây, tổng cộng 120 đường một lúc
max-bps=150000
total-quota=240
# không cho mượn trạm để chọc vào chính máy chủ hay mạng trong
denied-peer-ip=0.0.0.0-0.255.255.255
denied-peer-ip=10.0.0.0-10.255.255.255
denied-peer-ip=100.64.0.0-100.127.255.255
denied-peer-ip=127.0.0.0-127.255.255.255
denied-peer-ip=169.254.0.0-169.254.255.255
denied-peer-ip=172.16.0.0-172.31.255.255
denied-peer-ip=192.0.0.0-192.0.0.255
denied-peer-ip=192.168.0.0-192.168.255.255
denied-peer-ip=198.18.0.0-198.19.255.255
denied-peer-ip=224.0.0.0-255.255.255.255
syslog
simple-log
C
)
# mỗi 20 phút phát một vé dùng trạm, vé hết hạn sau một ngày
cat > "$R/opt/ir/ve.sh" <<'C'
#!/bin/bash
D="$(dirname "$(readlink -f "$0")")"; U="$(( $(date +%s) + 86400 )):ir"
P=$(printf %s "$U" | openssl dgst -sha1 -hmac "$(cat "$D/goi.khoa")" -binary | base64)
mosquitto_pub -h 127.0.0.1 -p "${IR_PORT:-1884}" -u don -P "$(cat "$D/mk")" -q 1 -r -t aephuot1/pub/turn -m "$U $P"
C
chmod 700 "$R/opt/ir/ve.sh"
# chỉ máy chủ được phát vé, người dùng app không giả được
cat > "$R/opt/ir/quyen-ve.py" <<'P'
import json, os, sys
f = sys.argv[1]; d = json.load(open(f)); t = 'aephuot1/pub/turn'; n = 0
for r in d['roles']:
    if r['rolename'] == 'app' and not any(a['topic'] == t for a in r['acls']): r['acls'].append({'acltype': 'publishClientSend', 'topic': t, 'priority': 9, 'allow': False}); n = 1
if n: s = os.stat(f); json.dump(d, open(f + '.moi', 'w')); os.chmod(f + '.moi', s.st_mode & 0o777); os.chown(f + '.moi', s.st_uid, s.st_gid); os.replace(f + '.moi', f)
P
Q="$R/var/lib/mosquitto/quyen.json"
if ! grep -q 'pub/turn' "$Q"; then
  cp -p "$Q" "$Q.cu"; [ -n "$R" ] || systemctl stop mosquitto
  python3 "$R/opt/ir/quyen-ve.py" "$Q" || cp -p "$Q.cu" "$Q"
  [ -n "$R" ] || { systemctl start mosquitto; sleep 3; systemctl is-active -q mosquitto || { cp -p "$Q.cu" "$Q"; systemctl restart mosquitto; }; systemctl restart ir-don; }
fi
[ -n "$R" ] && { echo "Chạy thử: đã tạo file"; exit 0; }
chown turnserver:turnserver /etc/turnserver.conf; [ -f /etc/default/coturn ] && sed -i 's/^#\?TURNSERVER_ENABLED=.*/TURNSERVER_ENABLED=1/' /etc/default/coturn
printf '[Unit]\nAfter=mosquitto.service network-online.target\n[Service]\nType=oneshot\nExecStart=/opt/ir/ve.sh\n' > /etc/systemd/system/ir-ve.service
printf '[Timer]\nOnBootSec=1min\nOnUnitActiveSec=20min\n[Install]\nWantedBy=timers.target\n' > /etc/systemd/system/ir-ve.timer
ufw allow 3478/udp; ufw allow 3478/tcp; ufw allow 49160:49659/udp
systemctl start apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
systemctl daemon-reload; systemctl enable coturn; systemctl restart coturn; systemctl enable --now ir-ve.timer; sleep 2; systemctl start ir-ve.service; sleep 1
if systemctl is-active -q coturn && systemctl is-active -q mosquitto && systemctl is-active -q ir-ve.timer; then echo; echo "GỌI ĐIỆN: CÀI XONG"; else echo; echo "CÓ LỖI, chụp màn hình này gửi giúp"; systemctl --no-pager status coturn mosquitto ir-ve | tail -30; fi
