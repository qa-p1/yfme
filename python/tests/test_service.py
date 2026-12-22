import http.server
import json
import os
import socket
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'src'))
import yfme_service  # noqa: E402

PAGE = b"""<html><head><title>Sea trial</title>
<meta property="og:title" content="Sea trial clip"></head>
<body><video src="/clip.mp4"></video></body></html>"""


class _H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/clip.mp4':
            body = b'\x00\x00\x00\x18ftypmp42' + b'\x00' * 2000
            ctype = 'video/mp4'
        else:
            body, ctype = PAGE, 'text/html'
        self.send_response(200)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


class ServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.httpd = http.server.ThreadingHTTPServer(('127.0.0.1', 0), _H)
        threading.Thread(target=cls.httpd.serve_forever, daemon=True).start()
        cls.base = f'http://127.0.0.1:{cls.httpd.server_address[1]}'
        cls.tmp = tempfile.mkdtemp()
        cls.svc = yfme_service.Service(cls.tmp)

    def test_js_provider_registers(self):
        self.assertTrue(self.svc.js_ready)
        from yt_dlp.extractor.youtube.jsc.provider import _jsc_providers
        names = [p.PROVIDER_NAME for p in _jsc_providers.value.values()]
        self.assertIn('yfme', names)

    def test_generic_page_finds_video(self):
        r = self.svc.probe(self.base + '/page')
        self.assertEqual(r['kind'], 'media')
        self.assertTrue(any(f['url'].endswith('/clip.mp4') for f in r['formats']))

    def test_classify(self):
        self.assertEqual(yfme_service.classify_error(Exception('ERROR: Sign in to confirm you are not a bot'))['code'], 'login')
        self.assertEqual(yfme_service.classify_error(Exception('Unsupported URL: x'))['code'], 'unsupported')
        self.assertEqual(yfme_service.classify_error(Exception('Video unavailable'))['code'], 'unavailable')

    def test_wire_protocol_and_js_roundtrip(self):
        a, b = socket.socketpair()
        threading.Thread(target=yfme_service.serve_connection, args=(b, 'tok', self.svc), daemon=True).start()
        f = a.makefile('rw', encoding='utf-8', newline='\n')
        f.write(json.dumps({'id': 'h', 'op': 'hello', 'token': 'tok'}) + '\n'); f.flush()
        hello = json.loads(f.readline())
        self.assertTrue(hello['ok'])
        self.assertTrue(hello['result']['js'])
        f.write(json.dumps({'id': 'a1', 'op': 'probe', 'url': self.base + '/page'}) + '\n'); f.flush()
        msg = json.loads(f.readline())
        self.assertEqual(msg['re'], 'a1')
        self.assertTrue(msg['ok'])
        # The service can ask the app to run JS on a live connection.
        bridge_holder = {}
        def ask():
            yfme_service._local.bridge = bridge_holder['b']
            bridge_holder['out'] = bridge_holder['b'].ask('js', script='1+1')
        # find the live bridge by asking through a fresh Bridge on the server side socket
        bridge_holder['b'] = yfme_service.Bridge(b)
        t = threading.Thread(target=ask); t.start()
        req = json.loads(f.readline())
        self.assertEqual(req['op'], 'js')
        f.write(json.dumps({'re': req['id'], 'ok': True, 'result': '2'}) + '\n'); f.flush()
        # the server reader routes replies to the connection's own bridge; route manually here
        bridge_holder['b'].resolve({'re': req['id'], 'ok': True, 'result': '2'})
        t.join(5)
        self.assertEqual(bridge_holder['out'], '2')

    def test_cookie_header_drops_attributes(self):
        v = 'tt_chain_token=abc; Domain=.tiktok.com; Path=/; Secure; Expires=1800000000; ttwid=1%7Cx; Domain=.tiktok.com; Path=/'
        self.assertEqual(yfme_service.cookie_header(v), 'tt_chain_token=abc; ttwid=1%7Cx')
        self.assertIsNone(yfme_service.cookie_header(''))

    def test_bad_token_closes(self):
        a, b = socket.socketpair()
        threading.Thread(target=yfme_service.serve_connection, args=(b, 'tok', self.svc), daemon=True).start()
        a.sendall(b'{"op":"hello","token":"nope"}\n')
        self.assertEqual(a.recv(10), b'')


if __name__ == '__main__':
    unittest.main()
