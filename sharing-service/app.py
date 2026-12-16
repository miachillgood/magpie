"""Magpie's invite-only publishing service. Run behind HTTPS in production."""
from contextlib import contextmanager, closing
import hashlib
import hmac
import html
import json
import os
import re
import secrets
import sqlite3
import time

ENABLED = os.environ.get('MAGPIE_SHARING_ENABLED') == '1'
DB = os.environ.get('MAGPIE_DB', 'packs.sqlite3')
BASE = os.environ.get('MAGPIE_PUBLIC_URL', 'http://localhost:8787').rstrip('/')
PUBLISH_KEY = os.environ.get('MAGPIE_PUBLISH_KEY', '')
LIMIT = 2_000_000
ID = re.compile(r'^[A-Za-z0-9_-]{20,50}$')


@contextmanager
def connection():
    with closing(sqlite3.connect(DB, timeout=10)) as db, db:
        db.execute('PRAGMA journal_mode=WAL')
        db.execute('CREATE TABLE IF NOT EXISTS packs (id TEXT PRIMARY KEY, payload TEXT NOT NULL, secret TEXT NOT NULL, visibility TEXT NOT NULL, approved INTEGER DEFAULT 0, created REAL NOT NULL)')
        yield db


def validate(pack):
    if not isinstance(pack, dict) or type(pack.get('version')) is not int or pack['version'] != 1:
        raise ValueError('Unsupported pack version')
    clean = {'version': 1}
    for key, limit in [('title', 100), ('summary', 1000), ('author', 100)]:
        value = pack.get(key, '')
        if not isinstance(value, str) or len(value) > limit or (key == 'title' and not value.strip()):
            raise ValueError('Invalid ' + key)
        clean[key] = value
    words = pack.get('words')
    if not isinstance(words, list) or not 1 <= len(words) <= 1000:
        raise ValueError('Expected 1–1000 words')
    clean['words'] = []
    for row in words:
        if not isinstance(row, dict):
            raise ValueError('Invalid word')
        item = {}
        for key in ['word', 'meaning', 'partOfSpeech', 'example', 'translation']:
            value = row.get(key, '')
            if not isinstance(value, str) or len(value) > (200 if key == 'word' else 2000):
                raise ValueError('Invalid field')
            if key == 'word' and not value.strip():
                raise ValueError('Empty word')
            item[key] = value
        clean['words'].append(item)
    return clean


def page(pack, identifier):
    esc = html.escape
    rows = ''.join('<article><h2>' + esc(w['word']) + '</h2><p>' + esc(w['meaning']) + '</p><p class="example">' + esc(w['example']) + '</p><p class="muted">' + esc(w['translation']) + '</p></article>' for w in pack['words'])
    return ('<!doctype html><html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
            '<meta name="robots" content="noindex"><title>' + esc(pack['title']) + ' · Magpie</title>'
            '<style>body{font:17px/1.65 system-ui;background:#f6f2e9;color:#23313b;max-width:760px;margin:auto;padding:28px}header{margin:30px 0}h1{font-size:36px;line-height:1.2}h2{font-size:22px;margin:0}article{background:white;border-radius:20px;padding:22px;margin:14px 0}p{margin:8px 0}.muted{color:#626b70;font-size:15px}.example{font-style:italic}a{display:inline-block;color:#23313b;background:#f0cd70;padding:12px 20px;border-radius:30px;text-decoration:none;font-weight:650}footer{margin:32px 0}</style>'
            '<header><strong>Magpie</strong><h1>' + esc(pack['title']) + '</h1><p>' + esc(pack['summary']) + '</p><p class="muted">' + esc(pack['author']) + ' · ' + str(len(pack['words'])) + ' 个词</p>'
            '<a href="/download/' + identifier + '">下载词集，在 Magpie 中打开</a><p class="muted">不安装 App 也可以阅读。下载后打开分享菜单，选择 Magpie，再收藏或挑选要学的词。</p></header>'
            + rows + '<footer class="muted">内容由分享者提供。下载不会包含作者的学习进度。<br>如有不合适内容，可将本页链接发送给分享者或服务管理员。</footer></html>').encode()


def app(env, start_response):
    method = env.get('REQUEST_METHOD', 'GET')
    path = env.get('PATH_INFO', '/')
    auth = env.get('HTTP_AUTHORIZATION', '')
    token = auth[7:] if auth.startswith('Bearer ') and auth.isascii() else ''

    def respond(status, value, content_type='application/json; charset=utf-8', extra=None):
        data = value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False, separators=(',', ':')).encode()
        headers = [('Content-Type', content_type), ('Content-Length', str(len(data))), ('Cache-Control', 'no-store'),
                   ('X-Content-Type-Options', 'nosniff'), ('Referrer-Policy', 'no-referrer'),
                   ('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")]
        start_response(status, headers + (extra or []))
        return [data]

    try:
        if not ENABLED:
            return respond('503 Service Unavailable', {'error': 'Sharing disabled'})
        if path == '/health' and method == 'GET':
            return respond('200 OK', {'ok': True})
        if path == '/api/packs' and method == 'POST':
            if not PUBLISH_KEY or not PUBLISH_KEY.isascii() or not hmac.compare_digest(token, PUBLISH_KEY):
                return respond('401 Unauthorized', {'error': 'Publishing requires an invitation'})
            length = int(env.get('CONTENT_LENGTH') or 0)
            if not 0 < length <= LIMIT:
                return respond('413 Payload Too Large', {'error': 'Maximum 2 MB'})
            body = json.loads(env['wsgi.input'].read(length))
            pack = validate(body['pack'])
            payload = json.dumps(pack, ensure_ascii=False, separators=(',', ':'))
            if len(payload.encode()) > LIMIT:
                return respond('413 Payload Too Large', {'error': 'Maximum 2 MB'})
            visibility = body.get('visibility', 'unlisted')
            if visibility not in ['unlisted', 'public']:
                raise ValueError('Invalid visibility')
            identifier = secrets.token_urlsafe(18)
            secret = secrets.token_urlsafe(32)
            with connection() as db:
                db.execute("BEGIN IMMEDIATE")
                # Bound beta publishing even if an invitation is shared accidentally.
                count = db.execute('SELECT COUNT(*) FROM packs WHERE created > ?', (time.time() - 3600,)).fetchone()[0]
                if count >= 60:
                    return respond('429 Too Many Requests', {'error': 'Please try later'})
                db.execute('INSERT INTO packs(id,payload,secret,visibility,created) VALUES(?,?,?,?,?)',
                           (identifier, payload, hashlib.sha256(secret.encode()).hexdigest(), visibility, time.time()))
            return respond('201 Created', {'id': identifier, 'url': BASE + '/p/' + identifier, 'token': secret, 'title': pack['title'], 'visibility': visibility})
        if path == '/api/packs' and method == 'GET':
            with connection() as db:
                rows = db.execute("SELECT payload FROM packs WHERE visibility='public' AND approved=1 ORDER BY created DESC LIMIT 30").fetchall()
            catalog = []
            size = 2
            for row in rows:
                encoded_size = len(row[0].encode()) + int(bool(catalog))
                if size + encoded_size <= LIMIT:
                    catalog.append(json.loads(row[0]))
                    size += encoded_size
            return respond('200 OK', catalog)
        match = re.fullmatch(r'/(api/packs|p|download)/([A-Za-z0-9_-]{20,50})', path)
        if match:
            kind, identifier = match.groups()
            with connection() as db:
                row = db.execute('SELECT payload,secret FROM packs WHERE id=?', (identifier,)).fetchone()
                if not row:
                    return respond('404 Not Found', {'error': 'Link removed or not found'})
                if method == 'DELETE' and kind == 'api/packs':
                    if not hmac.compare_digest(hashlib.sha256(token.encode()).hexdigest(), row[1]):
                        return respond('403 Forbidden', {'error': 'Invalid management token'})
                    db.execute('DELETE FROM packs WHERE id=?', (identifier,))
                    return respond('200 OK', {'deleted': True})
                if method == 'GET':
                    pack = json.loads(row[0])
                    if kind == 'p':
                        return respond('200 OK', page(pack, identifier), 'text/html; charset=utf-8')
                    if kind == 'download':
                        return respond('200 OK', pack, 'application/vnd.magpie.wordpack+json', [('Content-Disposition', 'attachment; filename="Magpie.magpie"')])
                    return respond('200 OK', pack)
            return respond('405 Method Not Allowed', {'error': 'Method not allowed'})
        return respond('404 Not Found', {'error': 'Not found'})
    except (ValueError, KeyError, TypeError, RecursionError):
        return respond('400 Bad Request', {'error': 'Invalid word collection'})
    except sqlite3.Error:
        return respond('503 Service Unavailable', {'error': 'Please try later'})


if __name__ == '__main__':
    if not ENABLED:
        raise SystemExit('Sharing disabled. Set MAGPIE_SHARING_ENABLED=1 to opt in.')
    from wsgiref.simple_server import make_server, WSGIRequestHandler

    class QuietHandler(WSGIRequestHandler):
        def log_message(self, *args):
            # Unlisted links are bearer links. Keep paths out of logs.
            pass

    with make_server('127.0.0.1', 8787, app, handler_class=QuietHandler) as server:
        print('Magpie sharing development server: http://127.0.0.1:8787')
        server.serve_forever()
