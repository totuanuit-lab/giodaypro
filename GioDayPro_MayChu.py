# -*- coding: utf-8 -*-
"""
GiờDạy Pro v3 – MÁY CHỦ MẠNG LAN (Python 3.8+, chỉ dùng thư viện chuẩn)
 - Phục vụ ứng dụng cho mọi máy trong cùng mạng: http://<IP-máy-tính>:8686
 - Lưu dữ liệu cứng vào ổ đĩa: thư mục DuLieu/ cạnh tệp này (KHÔNG đưa thư mục này lên GitHub)
 - Tự sao lưu: DuLieu/SaoLuu/ (giữ 90 bản gần nhất), gói năm học: DuLieu/LuuTru/

Chạy:   python GioDayPro_MayChu.py [cổng]
Tuỳ chọn (biến môi trường):
   GDP_PIN=246810              mã PIN cố định (mặc định: ngẫu nhiên 6 số, đổi mỗi lần chạy)
   GDP_ORIGINS=https://ten.github.io   cho phép bản online (GitHub Pages) trên CHÍNH máy này đồng bộ qua http://localhost
   GDP_BIND=0.0.0.0            địa chỉ lắng nghe (127.0.0.1 = chỉ máy này)
   GDP_HOSTS=maytinh.lan       thêm tên máy/tên miền được phép truy cập (phân cách bằng dấu phẩy)
   GDP_LOCAL_NOPIN=0           bắt buộc nhập PIN cả khi mở http://localhost trên chính máy chủ
Quản lý thiết bị:
   python GioDayPro_MayChu.py --devices        liệt kê thiết bị đã ghép nối
   python GioDayPro_MayChu.py --revoke-all     thu hồi tất cả thiết bị
"""
import json, os, socket, sys, threading, time, glob, re, shutil, secrets, hashlib, hmac
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import unquote

ARGS = [a for a in sys.argv[1:] if not a.startswith('--')]
FLAGS = {a for a in sys.argv[1:] if a.startswith('--')}
PORT = int(ARGS[0]) if ARGS else 8686
BIND = os.environ.get('GDP_BIND', '0.0.0.0')
BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'DuLieu'); BLOBS = os.path.join(DATA, 'Anh'); BK = os.path.join(DATA, 'SaoLuu'); ARCH = os.path.join(DATA, 'LuuTru')
for d in (DATA, BLOBS, BK, ARCH): os.makedirs(d, exist_ok=True)
STATE = os.path.join(DATA, 'state.json'); META = os.path.join(DATA, 'meta.json'); TOKENS = os.path.join(DATA, 'tokens.json')
LOCK = threading.Lock()
MAX_STATE = 150 * 1024 * 1024      # dữ liệu chính (JSON)
MAX_BLOB = 40 * 1024 * 1024        # một ảnh minh chứng (dataURL)
MAX_ARCH = 300 * 1024 * 1024       # gói lưu trữ năm học
MAX_SMALL = 1024 * 1024            # ghép nối, dọn ảnh
EXTRA_ORIGINS = {o.strip().rstrip('/') for o in os.environ.get('GDP_ORIGINS', '').split(',') if o.strip()}
LOCAL_NOPIN = os.environ.get('GDP_LOCAL_NOPIN', '1') != '0'
STATIC = {'/manifest.webmanifest': 'application/manifest+json', '/sw.js': 'text/javascript; charset=utf-8',
          '/icons/icon-192.png': 'image/png', '/icons/icon-512.png': 'image/png', '/icons/icon-maskable-512.png': 'image/png'}

# ---- BẢO MẬT: ghép nối bằng mã PIN → mỗi thiết bị nhận một khoá riêng (token); máy chủ chỉ lưu mã băm SHA-256 ----
PIN = os.environ.get('GDP_PIN') or '%06d' % secrets.randbelow(1000000)
FAILS = {}                 # ip -> [số lần sai, khoá đến]
GFAIL = [0, 0.0, 0.0]      # tổng số lần sai toàn máy chủ trong cửa sổ 10 phút: [số lần, bắt đầu cửa sổ, khoá đến]
def th(tok): return hashlib.sha256(tok.encode('utf-8')).hexdigest()
def write_atomic(path, data, binary=False):
    tmp = path + '.tmp'
    with open(tmp, 'wb' if binary else 'w', **({} if binary else {'encoding': 'utf-8'})) as f: f.write(data)
    os.replace(tmp, path)
def load_tokens():
    try:
        with open(TOKENS, encoding='utf-8') as f: t = json.load(f)
    except Exception: return {}
    if not isinstance(t, dict): return {}
    # chuyển khoá dạng thường (bản v2) sang mã băm
    if any(not re.fullmatch(r'[0-9a-f]{64}', k) for k in t):
        t = {(k if re.fullmatch(r'[0-9a-f]{64}', k) else th(k)): v for k, v in t.items()}; save_tokens(t)
    return t
def save_tokens(t):
    write_atomic(TOKENS, json.dumps(t, ensure_ascii=False, indent=1))
    try: os.chmod(TOKENS, 0o600)
    except Exception: pass

def app_file():
    for n in ('index.html', 'GioDayPro_QuanLyGiangDay.html'):
        p = os.path.join(BASE, n)
        if os.path.isfile(p): return p
    c = sorted(glob.glob(os.path.join(BASE, '*GioDayPro*.html')))
    return c[0] if c else None

def lan_ips():
    ips = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.connect(('10.255.255.255', 1)); ips.add(s.getsockname()[0]); s.close()
    except Exception: pass
    try:
        for i in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET): ips.add(i[4][0])
    except Exception: pass
    return sorted(i for i in ips if not i.startswith('127.'))

def allowed_hosts():
    h = {'localhost', '127.0.0.1', '[::1]', socket.gethostname().lower(), socket.gethostname().lower() + '.local'}
    h.update(lan_ips()); h.update(x.strip().lower() for x in os.environ.get('GDP_HOSTS', '').split(',') if x.strip()); return h
HOSTS = allowed_hosts(); HOSTS_AT = time.time()

def read_meta():
    try:
        with open(META, encoding='utf-8') as f: return json.load(f)
    except Exception: return {'rev': 0}

def backup():
    if not os.path.exists(STATE): return
    dst = os.path.join(BK, time.strftime('state_%Y%m%d_%H%M.json'))
    if not os.path.exists(dst): shutil.copy2(STATE, dst)
    for f in sorted(glob.glob(os.path.join(BK, 'state_*.json')))[:-90]: os.remove(f)

SAFE = re.compile(r'[A-Za-z0-9_\-][A-Za-z0-9_.\-]{0,127}\Z')

class H(BaseHTTPRequestHandler):
    server_version = 'GioDayPro/3'; sys_version = ''
    timeout = 60
    def log_message(self, fmt, *a): sys.stdout.write('%s  %s  %s\n' % (time.strftime('%H:%M:%S'), self.client_address[0], fmt % a))
    # ---------- kiểm tra Host / Origin (chống DNS rebinding, chống trang web lạ gọi vào) ----------
    def host_ok(self):
        global HOSTS, HOSTS_AT
        h = (self.headers.get('Host') or '').strip().lower()
        if not h: return False
        name = h.rsplit(':', 1)[0] if not h.endswith(']') else h
        if name in HOSTS: return True
        if time.time() - HOSTS_AT > 30: HOSTS = allowed_hosts(); HOSTS_AT = time.time()   # IP đổi (DHCP)
        return name in HOSTS
    def origin(self): return self.headers.get('Origin')
    def same_origin(self):
        o = self.origin(); return o is not None and o.lower() == 'http://' + (self.headers.get('Host') or '').lower()
    def origin_allowed(self):
        o = self.origin()
        if o is None: return True                    # cùng nguồn (trình duyệt không gửi Origin với GET) hoặc công cụ dòng lệnh
        if self.same_origin(): return True
        if o == 'null': return True                  # mở tệp index.html trực tiếp (file://) – vẫn phải có token
        return o.rstrip('/') in EXTRA_ORIGINS
    def cors(self):
        o = self.origin()
        if o and not self.same_origin() and self.origin_allowed():
            self.send_header('Access-Control-Allow-Origin', o); self.send_header('Vary', 'Origin')
            self.send_header('Access-Control-Allow-Methods', 'GET,PUT,POST,OPTIONS'); self.send_header('Access-Control-Allow-Headers', 'Content-Type, X-GDP-Token')
            self.send_header('Access-Control-Max-Age', '600')
            if self.headers.get('Access-Control-Request-Private-Network'): self.send_header('Access-Control-Allow-Private-Network', 'true')
    def sec_headers(self, html=False):
        self.send_header('X-Content-Type-Options', 'nosniff'); self.send_header('Referrer-Policy', 'no-referrer')
        self.send_header('X-Frame-Options', 'DENY'); self.send_header('Cross-Origin-Resource-Policy', 'same-site')
        self.send_header('Permissions-Policy', 'camera=(self), microphone=(), geolocation=(), payment=(), usb=()')
        if html: self.send_header('Content-Security-Policy', "frame-ancestors 'none'; base-uri 'none'; object-src 'none'")
        else: self.send_header('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
    def local_trusted(self):
        # chỉ chính máy chủ, mở http://localhost:PORT (cùng nguồn) mới được miễn PIN
        if not LOCAL_NOPIN or self.client_address[0] not in ('127.0.0.1', '::1', '::ffff:127.0.0.1'): return False
        h = (self.headers.get('Host') or '').lower()
        if h not in ('localhost:%d' % PORT, '127.0.0.1:%d' % PORT, '[::1]:%d' % PORT): return False
        o = self.origin()
        return o is None or o.lower() == 'http://' + h
    def authed(self):
        if self.local_trusted(): return True
        t = self.headers.get('X-GDP-Token') or ''
        if not t or len(t) > 200: return False
        return th(t) in load_tokens()
    def send(self, code, body=b'', ctype='application/json; charset=utf-8', html=False):
        if isinstance(body, str): body = body.encode('utf-8')
        self.send_response(code); self.cors(); self.sec_headers(html)
        self.send_header('Content-Type', ctype); self.send_header('Content-Length', str(len(body))); self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        if self.command != 'HEAD': self.wfile.write(body)
    def body(self, limit):
        try: n = int(self.headers.get('Content-Length') or 0)
        except ValueError: n = -1
        if n < 0: raise ValueError('len')
        if n > limit: raise OverflowError('too big')
        return self.rfile.read(n) if n else b''
    def guard(self):
        if not self.host_ok(): self.send(421, '{"error":"host"}'); print('  ! Từ chối Host lạ: %s' % self.headers.get('Host')); return False
        if not self.origin_allowed(): self.send(403, '{"error":"origin"}'); return False
        return True
    # ---------- ghép nối ----------
    def pair(self):
        ip = self.client_address[0]; now = time.time(); f = FAILS.get(ip, [0, 0])
        if GFAIL[2] > now or f[1] > now:
            return self.send(429, json.dumps({'error': 'Nhập sai nhiều lần – thử lại sau %d giây' % (max(GFAIL[2], f[1]) - now)}, ensure_ascii=False))
        try: j = json.loads(self.body(MAX_SMALL).decode('utf-8') or '{}')
        except Exception: j = {}
        if not isinstance(j, dict): j = {}
        if not hmac.compare_digest(str(j.get('pin', '')).strip().encode(), PIN.encode()):
            f[0] += 1
            if f[0] >= 5: f = [0, now + 300]
            FAILS[ip] = f
            if now - GFAIL[1] > 600: GFAIL[0], GFAIL[1] = 0, now
            GFAIL[0] += 1
            if GFAIL[0] >= 20: GFAIL[0], GFAIL[2] = 0, now + 600; print('  ! Quá nhiều lần nhập sai PIN – tạm khoá ghép nối 10 phút')
            time.sleep(0.5)
            return self.send(403, json.dumps({'error': 'Mã PIN không đúng'}, ensure_ascii=False))
        FAILS.pop(ip, None)
        name = re.sub(r'[\x00-\x1f<>]', '', str(j.get('name', '')))[:60]
        with LOCK:
            t = load_tokens(); tok = secrets.token_urlsafe(32)
            t[th(tok)] = {'name': name, 'ip': ip, 'created': time.strftime('%Y-%m-%d %H:%M:%S')}; save_tokens(t)
        print('  Đã ghép nối thiết bị: %s (%s)' % (name, ip))
        return self.send(200, json.dumps({'token': tok}))
    def do_OPTIONS(self):
        if not self.guard(): return
        self.send(204)
    def do_HEAD(self): self.do_GET()
    def do_GET(self):
        if not self.guard(): return
        p = unquote(self.path.split('?')[0])
        if p in ('/', '/index.html'):
            f = app_file()
            if not f: return self.send(404, 'Thiếu tệp index.html cạnh máy chủ', 'text/plain; charset=utf-8')
            with open(f, 'rb') as fh: return self.send(200, fh.read(), 'text/html; charset=utf-8', html=True)
        if p in STATIC:
            fp = os.path.join(BASE, *p.strip('/').split('/'))
            if not os.path.isfile(fp): return self.send(404, '{}')
            with open(fp, 'rb') as fh: return self.send(200, fh.read(), STATIC[p])
        if p == '/api/ping':
            ok = self.authed()
            return self.send(200, json.dumps({'app': 'GioDayPro', 'v': 3, 'auth': True, 'authed': ok, 'host': socket.gethostname() if ok else None,
                                              'urls': ['http://%s:%d' % (i, PORT) for i in lan_ips()] if ok else [], 'rev': read_meta().get('rev', 0) if ok else None, 'time': time.time()}))
        if not p.startswith('/api/'): return self.send(404, '{}')
        if not self.authed(): return self.send(401, '{"error":"auth"}')
        if p == '/api/state':
            with LOCK:
                m = read_meta(); st = None
                if os.path.exists(STATE):
                    with open(STATE, encoding='utf-8') as f: st = f.read()
            return self.send(200, '{"rev":%d,"state":%s}' % (int(m.get('rev', 0)), st or 'null'))
        if p == '/api/blobs': return self.send(200, json.dumps([os.path.splitext(x)[0] for x in os.listdir(BLOBS) if x.endswith('.txt')]))
        if p.startswith('/api/blob/'):
            k = p[10:]
            if not SAFE.match(k): return self.send(400, '{}')
            fp = os.path.join(BLOBS, k + '.txt')
            if not os.path.isfile(fp): return self.send(404, '{}')
            with open(fp, 'rb') as f: return self.send(200, f.read(), 'text/plain; charset=utf-8')
        self.send(404, '{}')
    def do_PUT(self):
        if not self.guard(): return
        p = unquote(self.path.split('?')[0])
        try:
            if p == '/api/pair': return self.pair()
            if not self.authed():
                self.close_connection = True; return self.send(401, '{"error":"auth"}')
            if p == '/api/state':
                try: j = json.loads(self.body(MAX_STATE).decode('utf-8'))
                except (ValueError, UnicodeDecodeError): return self.send(400, '{"error":"json"}')
                if not isinstance(j, dict) or 'state' not in j or not isinstance(j['state'], (dict, type(None))): return self.send(400, '{"error":"format"}')
                with LOCK:
                    m = read_meta()
                    if j.get('baseRev') is not None and j.get('baseRev') != m.get('rev', 0): return self.send(409, json.dumps({'rev': m.get('rev', 0)}))
                    backup(); write_atomic(STATE, json.dumps(j['state'], ensure_ascii=False))
                    m['rev'] = int(m.get('rev', 0)) + 1; m['updated'] = time.strftime('%Y-%m-%d %H:%M:%S'); m['by'] = self.client_address[0]
                    write_atomic(META, json.dumps(m))
                return self.send(200, json.dumps({'rev': m['rev']}))
            if p == '/api/gc':
                # dọn ảnh không còn được dữ liệu tham chiếu (cũ hơn 7 ngày) → chuyển vào Anh/_Rac (không xoá hẳn)
                try: keep = set(map(str, json.loads(self.body(MAX_STATE).decode('utf-8') or '{}').get('keep') or []))
                except Exception: return self.send(400, '{}')
                if not keep: return self.send(200, '{"moved":0}')
                rac = os.path.join(BLOBS, '_Rac'); os.makedirs(rac, exist_ok=True); n = 0; lim = time.time() - 7 * 86400
                for x in os.listdir(BLOBS):
                    fp = os.path.join(BLOBS, x)
                    if x.endswith('.txt') and os.path.isfile(fp) and x[:-4] not in keep and os.path.getmtime(fp) < lim: shutil.move(fp, os.path.join(rac, x)); n += 1
                return self.send(200, json.dumps({'moved': n}))
            if p.startswith('/api/blob/'):
                k = p[10:]
                if not SAFE.match(k): return self.send(400, '{}')
                write_atomic(os.path.join(BLOBS, k + '.txt'), self.body(MAX_BLOB), True); return self.send(200, '{}')
            if p.startswith('/api/archive/'):
                k = p[13:]
                if not SAFE.match(k): return self.send(400, '{}')
                write_atomic(os.path.join(ARCH, 'GioDayPro_' + k + '.json'), self.body(MAX_ARCH), True); return self.send(200, '{}')
            self.send(404, '{}')
        except OverflowError:
            self.close_connection = True; return self.send(413, '{"error":"too_large"}')
        except ValueError:
            self.close_connection = True; return self.send(400, '{"error":"length"}')
    do_POST = do_PUT

def cli():
    if '--revoke-all' in FLAGS:
        save_tokens({}); print('Đã thu hồi tất cả thiết bị.'); return True
    if '--devices' in FLAGS:
        t = load_tokens(); print('Thiết bị đã ghép nối: %d' % len(t))
        for v in t.values(): print('  - %-30s %-16s %s' % (v.get('name', ''), v.get('ip', ''), v.get('created', '')))
        return True
    return False

if __name__ == '__main__':
    if cli(): sys.exit(0)
    load_tokens()   # chuyển khoá cũ sang mã băm
    srv = ThreadingHTTPServer((BIND, PORT), H); srv.daemon_threads = True
    print('=' * 64); print('  GIỜDẠY PRO v3 – MÁY CHỦ MẠNG LAN   (Ctrl+C để dừng)'); print('=' * 64)
    print('  Dữ liệu lưu tại: ' + DATA)
    print('  Trên máy này mở:  http://localhost:%d' % PORT)
    if BIND != '127.0.0.1':
        for i in lan_ips(): print('  Điện thoại/máy khác cùng wifi mở:  http://%s:%d' % (i, PORT))
    if EXTRA_ORIGINS: print('  Cho phép trang online: ' + ', '.join(sorted(EXTRA_ORIGINS)))
    print('-' * 64); print('  MÃ PIN GHÉP NỐI THIẾT BỊ:  %s   (chỉ nhập 1 lần trên mỗi điện thoại/máy khác)' % PIN)
    print('  Thiết bị đã ghép nối: %d  (thu hồi: python GioDayPro_MayChu.py --revoke-all)' % len(load_tokens()))
    print('  Lưu ý: mạng LAN dùng http (không mã hoá đường truyền) – hãy bật "Mật khẩu bảo vệ dữ liệu" trong ứng dụng.')
    print('=' * 64)
    try: srv.serve_forever()
    except KeyboardInterrupt: pass
