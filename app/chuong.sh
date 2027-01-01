#!/bin/bash
# Chuông đánh thức app đã tắt, cho máy chủ Immortal Rider. Chạy bằng root. Chạy lại cũng không hỏng.
# File khoá Firebase được dán ngay trên máy chủ, không nằm trong file này và không gửi đi đâu.
R="${R:-}"; set -eu; export DEBIAN_FRONTEND=noninteractive
[ -n "$R" ] || [ "$(id -u)" = 0 ] || { echo "Can chay bang root"; exit 1; }
[ -f "$R/opt/ir/mk" ] || { echo "May nay chua cai may chu Immortal Rider"; exit 1; }
if [ -z "$R" ]; then for i in 1 2 3 4 5; do apt-get update && apt-get install -y python3-cryptography && break; sleep 20; done; fi
python3 -c 'import cryptography' || { echo "CHUA CAI DUOC, chay lai giup"; exit 1; }
cat > "$R/opt/ir/chuong.py" <<'PYEOF'
"""Chuông đánh thức: có cuộc gọi hay tin nhắn mà máy người nhận đang tắt app thì nhờ Google (FCM) đánh thức máy đó.
Chỉ gửi một chữ "c" (gọi) hoặc "m" (tin). Nội dung nằm trong thư đã mã hoá, máy chủ và Google đều không đọc được."""
import base64, hashlib, json, os, sqlite3, subprocess, sys, threading, time, urllib.error, urllib.parse, urllib.request
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
D = os.path.dirname(os.path.abspath(__file__)); PORT = os.environ.get('IR_PORT', '1884'); T = 'aephuot1/'; ABC = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'
KEY = json.load(open(os.environ.get('IR_KHOA', D + '/fcm.json'))); AUTH = os.environ.get('IR_AUTH', 'https://oauth2.googleapis.com/token'); FCM = os.environ.get('IR_FCM', 'https://fcm.googleapis.com/v1/projects/%s/messages:send' % KEY['project_id'])
pk = serialization.load_pem_private_key(KEY['private_key'].encode(), None); tok = ['', 0]; lock = threading.Lock()
b64u = lambda b: base64.urlsafe_b64encode(b).rstrip(b'=').decode()
def ve():
    """Vé vào Google, dùng được một giờ."""
    with lock:
        if time.time() < tok[1]: return tok[0]
        n = int(time.time()); h = b64u(b'{"alg":"RS256","typ":"JWT"}') + '.' + b64u(json.dumps({'iss': KEY['client_email'], 'scope': 'https://www.googleapis.com/auth/firebase.messaging', 'aud': 'https://oauth2.googleapis.com/token', 'iat': n, 'exp': n + 3600}).encode())
        j = h + '.' + b64u(pk.sign(h.encode(), padding.PKCS1v15(), hashes.SHA256()))
        r = json.load(urllib.request.urlopen(AUTH, urllib.parse.urlencode({'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion': j}).encode(), 15)); tok[:] = [r['access_token'], time.time() + r.get('expires_in', 3600) - 300]; return tok[0]
if len(sys.argv) > 1 and sys.argv[1] == 'thu': ve(); print('KHOA DUNG'); sys.exit(0)
db = sqlite3.connect(D + '/chuong.db', check_same_thread=False); db.execute('create table if not exists t(k text primary key, u text, f text, a real)'); db.execute('create index if not exists tu on t(u)')
def uid(der):
    """Tính lại mã tài khoản và địa chỉ hộp thư từ khoá công khai, y như trong app."""
    x = int.from_bytes(hashlib.sha256(der).digest(), 'big'); c = '-'.join(''.join(ABC[(x >> (256 - 5 * (i + 1))) & 31] for i in range(k, k + 4)) for k in (0, 4, 8)); return gid('@' + c)
def gid(c): return hashlib.pbkdf2_hmac('sha256', c.encode(), b'aephuot-v1', 60000, 48)[32:48].hex()
def ghi(t, p):
    _, _, u, dev = t.split('/')
    if not p:
        with lock: db.execute('delete from t where k=?', (t,)); db.commit()
        return
    w = json.loads(p); der = base64.b64decode(w['k']); m = base64.b64decode(w['m'])
    if uid(der) != u: return
    serialization.load_der_public_key(der).verify(base64.b64decode(w['s']), t.encode() + b'\0' + m, padding.PKCS1v15(), hashes.SHA256()); o = json.loads(m)
    if not (20 < len(o['f']) < 400): return
    with lock:
        db.execute('delete from t where f=?', (o['f'],)); db.execute('insert or replace into t values(?,?,?,?)', (t, u, o['f'], time.time()))
        for (k,) in db.execute('select k from t where u=? order by a desc limit -1 offset 4', (u,)).fetchall(): db.execute('delete from t where k=?', (k,))
        db.commit()
cho = {}; lan = {}; ml = threading.Lock()  # cho: thư chưa ai lấy của từng hộp; lan: những lần đã bấm chuông
def gui(f, b):
    q = {'message': {'token': f, 'data': {'b': b}, 'android': {'priority': 'high', 'ttl': '40s' if b == 'c' else '86400s', 'collapse_key': b}}}
    for i in range(3):
        try: urllib.request.urlopen(urllib.request.Request(FCM, json.dumps(q).encode(), {'Authorization': 'Bearer ' + ve(), 'Content-Type': 'application/json'}), timeout=10).read(); return
        except urllib.error.HTTPError as e:
            s = e.read().decode('utf8', 'ignore')
            if e.code == 404 or 'UNREGISTERED' in s:
                with lock: db.execute('delete from t where f=?', (f,)); db.commit()
                return
            if e.code == 401: tok[1] = 0
            elif e.code < 500 and e.code != 429: print('FCM', e.code, s[:200], flush=True); return
        except Exception as e: print('FCM', e, flush=True)
        time.sleep(1 + i)
hen = set()
def bam(u, b):
    time.sleep(float(os.environ.get('IR_DOI', '1.5' if b == 'c' else '4')))
    with ml:
        if (u, b) in hen: return
        hen.add((u, b))
    try:
        while True:
            n = time.time()
            with ml:
                if not any(n - a < 120 for a in cho.get(u, {}).values()): return  # máy đang mở app, đã tự lấy thư rồi
                l = [x for x in lan.get(u, []) if n - x[0] < 600]; lan[u] = l
                if len(l) >= 30: return  # không để ai phá bằng cách bấm chuông liên tục
                cach = max([0] + [(3 if b == 'c' else 10) - (n - x[0]) for x in l if x[1] == b])
                if cach <= 0: l.append((n, b)); break
            time.sleep(cach)  # vừa bấm xong: đợi chút, máy kia chưa lấy thư thì bấm lại
    finally:
        with ml: hen.discard((u, b))
    with lock: fs = [f for (f,) in db.execute('select f from t where u=?', (u,))]
    for f in fs: gui(f, b)
def nghe(t, r, p):
    a = t.split('/')
    if a[1] == 'in' and len(a) == 4:
        with ml:
            c = cho.setdefault(a[2], {})
            if p: c[a[3]] = time.time() if r == '0' else 0
            else: c.pop(a[3], None)
            if not c: cho.pop(a[2], None)
    elif a[1] == 'tk' and len(a) == 4: ghi(t, p)
    elif a[1] == 'ch' and len(a) == 3 and p in (b'c', b'm'): threading.Thread(target=bam, args=(a[2], p.decode()), daemon=True).start()
if __name__ == '__main__':
    p = subprocess.Popen(['mosquitto_sub', '-h', '127.0.0.1', '-p', PORT, '-u', 'don', '-P', open(D + '/mk').read().strip(), '-q', '1', '-t', T + 'in/#', '-t', T + 'tk/#', '-t', T + 'ch/#', '-F', '%r %t %x'], stdout=subprocess.PIPE, text=True)
    for x in p.stdout:
        try: r, t, h = x.rstrip('\n').split(' ', 2); nghe(t, r, bytes.fromhex(h))
        except Exception as e: print('bỏ qua', type(e).__name__, flush=True)
    sys.exit(1)
PYEOF
K="$R/opt/ir/fcm.json"
while ! { [ -s "$K" ] && python3 "$R/opt/ir/chuong.py" thu 2>/dev/null; }; do
  echo; echo "==== DAN NOI DUNG FILE KHOA FIREBASE VAO DAY, roi nhan Enter ===="
  (umask 077; : > "$K.moi"); while IFS= read -r d; do printf '%s\n' "$d" >> "$K.moi"; [ "$(printf %s "$d" | tr -d ' \r\t')" = "}" ] && break; done
  [ -s "$K.moi" ] || { rm -f "$K.moi"; echo "Khong doc duoc gi, chay lai giup"; exit 1; }
  if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["type"]=="service_account" and d["private_key"]' "$K.moi" 2>/dev/null; then mv "$K.moi" "$K"; python3 "$R/opt/ir/chuong.py" thu 2>/dev/null || { echo "KHOA DAN BI THIEU CHU HOAC SAI, dan lai tu dau giup."; rm -f "$K"; }
  else rm -f "$K.moi"; echo "KHOA DAN BI THIEU CHU, dan lai tu dau giup."; fi
done
chmod 600 "$K"
cat > "$R/opt/ir/quyen-chuong.py" <<'P'
import json, os, sys
f = sys.argv[1]; d = json.load(open(f)); n = 0
for r in d['roles']:
    if r['rolename'] == 'app':
        for t in ('aephuot1/ch/+', 'aephuot1/tk/+/+'):
            if not any(a['topic'] == t for a in r['acls']): r['acls'].append({'acltype': 'publishClientSend', 'topic': t, 'priority': 0, 'allow': True}); n = 1
if n: s = os.stat(f); json.dump(d, open(f + '.moi', 'w')); os.chmod(f + '.moi', s.st_mode & 0o777); os.chown(f + '.moi', s.st_uid, s.st_gid); os.replace(f + '.moi', f)
P
Q="$R/var/lib/mosquitto/quyen.json"
if ! grep -q 'aephuot1/tk/' "$Q"; then
  cp -p "$Q" "$Q.cu2"; [ -n "$R" ] || systemctl stop mosquitto
  python3 "$R/opt/ir/quyen-chuong.py" "$Q" || cp -p "$Q.cu2" "$Q"
  [ -n "$R" ] || { systemctl start mosquitto; sleep 3; systemctl is-active -q mosquitto || { cp -p "$Q.cu2" "$Q"; systemctl restart mosquitto; }; systemctl restart ir-don; systemctl start ir-ve.service 2>/dev/null || true; }
fi
[ -n "$R" ] && { echo "Chay thu: da tao file"; exit 0; }
chown mosquitto:mosquitto "$K" /opt/ir/chuong.py
cat > /etc/systemd/system/ir-chuong.service <<'C'
[Unit]
After=mosquitto.service network-online.target
[Service]
User=mosquitto
ExecStart=/usr/bin/python3 /opt/ir/chuong.py
Restart=always
RestartSec=10
[Install]
WantedBy=multi-user.target
C
systemctl daemon-reload; systemctl enable ir-chuong; systemctl restart ir-chuong; sleep 4
if systemctl is-active -q ir-chuong && systemctl is-active -q mosquitto; then echo; echo "CHUONG: CAI XONG"; else echo; echo "CO LOI, chup man hinh nay gui giup"; systemctl --no-pager status ir-chuong mosquitto | tail -30; fi
