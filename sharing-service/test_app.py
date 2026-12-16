import io
import json
import os
import tempfile
import unittest
import app

class SharingTests(unittest.TestCase):
    def setUp(self):
        app.ENABLED = True
        self.directory = tempfile.TemporaryDirectory()
        app.DB = os.path.join(self.directory.name, 'test.sqlite3')
        app.PUBLISH_KEY = 'test-invitation'
        app.BASE = 'https://example.test'
        self.pack = {'version': 1, 'title': '<script>alert(1)</script>', 'words': [{'word': 'coaster', 'meaning': '杯垫'}]}

    def tearDown(self):
        self.directory.cleanup()

    def request(self, path, method='GET', body=None, token=''):
        data = json.dumps(body).encode() if body is not None else b''
        env = {'REQUEST_METHOD': method, 'PATH_INFO': path, 'HTTP_AUTHORIZATION': 'Bearer ' + token, 'CONTENT_LENGTH': str(len(data)), 'wsgi.input': io.BytesIO(data)}
        response = []
        result = b''.join(app.app(env, lambda status, headers: response.append((status, dict(headers)))))
        return response[0][0], response[0][1], result

    def publish(self, visibility='unlisted'):
        status, _, body = self.request('/api/packs', 'POST', {'pack': self.pack, 'visibility': visibility}, app.PUBLISH_KEY)
        self.assertEqual(status, '201 Created')
        return json.loads(body)

    def test_private_link_preview_download_and_revoke(self):
        link = self.publish()
        self.assertEqual(json.loads(self.request('/api/packs')[2]), [])
        status, headers, body = self.request('/p/' + link['id'])
        self.assertEqual(status, '200 OK')
        self.assertIn(b'&lt;script&gt;', body)
        self.assertNotIn(b'<script>', body)
        self.assertEqual(headers['Cache-Control'], 'no-store')
        downloaded = json.loads(self.request('/download/' + link['id'])[2])
        self.assertEqual(downloaded['words'][0]['meaning'], '杯垫')
        self.assertNotIn('token', downloaded)
        self.assertEqual(self.request('/api/packs/' + link['id'], 'DELETE', token='wrong')[0], '403 Forbidden')
        self.assertEqual(self.request('/api/packs/' + link['id'], 'DELETE', token=link['token'])[0], '200 OK')
        self.assertEqual(self.request('/p/' + link['id'])[0], '404 Not Found')

    def test_public_requires_approval(self):
        link = self.publish('public')
        self.assertEqual(json.loads(self.request('/api/packs')[2]), [])
        with app.connection() as db:
            db.execute('UPDATE packs SET approved=1 WHERE id=?', (link['id'],))
        self.assertEqual(len(json.loads(self.request('/api/packs')[2])), 1)

    def test_auth_validation_and_private_fields(self):
        self.assertEqual(self.request('/api/packs', 'POST', {'pack': self.pack})[0], '401 Unauthorized')
        self.pack['words'] = []
        self.assertEqual(self.request('/api/packs', 'POST', {'pack': self.pack}, app.PUBLISH_KEY)[0], '400 Bad Request')
        self.pack['words'] = [{'word': 'receipt', 'repetitions': 99, 'location': 'home'}]
        link = self.publish()
        word = json.loads(self.request('/api/packs/' + link['id'])[2])['words'][0]
        self.assertNotIn('repetitions', word)
        self.assertNotIn('location', word)

    def test_actual_http_preview_download_cycle(self):
        import threading
        import urllib.request
        from wsgiref.simple_server import make_server, WSGIRequestHandler
        class QuietHandler(WSGIRequestHandler):
            def log_message(self, *args): pass
        server = make_server('127.0.0.1', 0, app.app, handler_class=QuietHandler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            origin = 'http://127.0.0.1:' + str(server.server_port)
            data = json.dumps({'pack': self.pack, 'visibility': 'unlisted'}).encode()
            request = urllib.request.Request(origin + '/api/packs', data=data, headers={'Authorization': 'Bearer ' + app.PUBLISH_KEY, 'Content-Type': 'application/json'})
            with urllib.request.urlopen(request) as response:
                link = json.load(response)
            with urllib.request.urlopen(origin + '/p/' + link['id']) as response:
                self.assertIn(b'coaster', response.read())
            with urllib.request.urlopen(origin + '/download/' + link['id']) as response:
                self.assertIn('attachment', response.headers['Content-Disposition'])
                self.assertEqual(json.load(response)['words'][0]['word'], 'coaster')
        finally:
            server.shutdown(); thread.join(); server.server_close()

    def test_disabled_service_does_not_open_database(self):
        app.ENABLED = False
        self.assertEqual(self.request('/api/packs')[0], '503 Service Unavailable')
        self.assertEqual(self.request('/api/packs', 'POST', {'pack': self.pack}, app.PUBLISH_KEY)[0], '503 Service Unavailable')
        self.assertFalse(os.path.exists(app.DB))

    def test_bad_invitations_limits_and_malformed_data(self):
        app.PUBLISH_KEY = ''
        self.assertEqual(self.request('/api/packs', 'POST', {'pack': self.pack})[0], '401 Unauthorized')
        app.PUBLISH_KEY = 'test'
        for invalid in [None, {'version': True}, {'title': ' '}, {'visibility': 'secret'},
                        {'words': [{'word': 'a'}] * 1001}, {'words': [{'word': ' '}]},
                        {'words': [{'word': 'abc', 'meaning': 'd' * 2001}]}]:
            body = {'pack': {**self.pack, **invalid}} if invalid else {}
            if invalid and 'visibility' in invalid:
                body['visibility'] = invalid['visibility']
            self.assertEqual(self.request('/api/packs', 'POST', body, 'test')[0], '400 Bad Request')
        body = {'pack': self.pack, 'extra': 'x' * app.LIMIT}
        self.assertEqual(self.request('/api/packs', 'POST', body, 'test')[0], '413 Payload Too Large')

    def test_moderation_with_app_fixture_and_revocation(self):
        import subprocess
        import sys
        from pathlib import Path
        root = Path(__file__).resolve().parent
        self.pack = json.loads((root.parent / 'docs/examples/cafe.magpie').read_text(encoding='utf8'))
        from unittest.mock import patch
        with patch.object(app.secrets, 'token_urlsafe', side_effect=['-leading-hyphen-collection', 'test-token']):
            link = self.publish('public')
        for action, expected in [('approve', [self.pack]), ('hide', []), ('approve', [self.pack])]:
            subprocess.run([sys.executable, '-B', str(root / 'moderate.py'), link['id'], action],
                           env=dict(os.environ, MAGPIE_DB=app.DB), check=True, capture_output=True)
            self.assertEqual(json.loads(self.request('/api/packs')[2]), expected)
            self.assertEqual(json.loads(self.request('/download/' + link['id'])[2]), self.pack)
        self.assertEqual(self.request('/api/packs/' + link['id'], 'DELETE', token=link['token'])[0], '200 OK')
        self.assertEqual(json.loads(self.request('/api/packs')[2]), [])
        for prefix in ['/p/', '/download/', '/api/packs/']:
            self.assertEqual(self.request(prefix + link['id'])[0], '404 Not Found')

    def test_rate_limit(self):
        for _ in range(60): self.publish()
        self.assertEqual(self.request('/api/packs', 'POST', {'pack': self.pack}, app.PUBLISH_KEY)[0], '429 Too Many Requests')

if __name__ == '__main__': unittest.main()
