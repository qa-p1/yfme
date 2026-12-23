import hashlib
import http.server
import json
import os
import shutil
import socket
import sys
import tempfile
import threading
import unittest
import zipfile
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'src'))
import yfme_service  # noqa: E402

FIXTURES = Path(__file__).parents[2] / 'test' / 'saver' / 'fixtures'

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

    def test_a_page_cannot_lead_to_the_home_network(self):
        there = 'http://1.1.1.1'
        no_proxy = mock.patch('urllib.request.getproxies', return_value={})
        no_proxy.start()
        self.addCleanup(no_proxy.stop)
        for host in ('192.168.1.1', '127.0.0.1', '169.254.169.254', '[::1]', 'localhost'):
            info = {'title': 'x', 'extractor_key': 'Generic', 'formats': [{'url': f'http://{host}/reboot.mp4', 'format_id': '0'}],
                    'thumbnail': f'http://{host}/reboot.png'}
            with yfme_service._only_there(there + '/page'):
                with self.assertRaises(yfme_service.Refused):
                    yfme_service._reachable(yfme_service.answer(info))
                with self.assertRaises(OSError):
                    socket.create_connection((host.strip('[]'), self.httpd.server_address[1]), 2)
        # What the person dropped is asked, also when it is their own.
        with yfme_service._only_there(self.base + '/page'):
            info = {'title': 'x', 'formats': [{'url': self.base + '/clip.mp4', 'format_id': '0'}, {'url': 'http://10.0.0.1/x.mp4'}]}
            told = yfme_service._reachable(yfme_service.answer(info))
            self.assertEqual([f['url'] for f in told['formats']], [self.base + '/clip.mp4'])
        socket.create_connection(self.httpd.server_address, 2).close()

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


class RecordedAnswers(unittest.TestCase):
    """The same files are read by the Dart tests: both sides mean the same by them."""

    def test_what_the_app_is_told(self):
        seen = 0
        for path in sorted(FIXTURES.glob('*.json')):
            with self.subTest(path.stem):
                case = json.loads(path.read_text(encoding='utf-8'))
                if 'error' in case:
                    with self.assertRaises(yfme_service.Refused) as r:
                        yfme_service.answer(case['info'], case['warnings'])
                    self.assertEqual(yfme_service.classify_error(r.exception), case['error'])
                else:
                    self.assertEqual(yfme_service.answer(case['info']), case['answer'])
                seen += 1
        self.assertGreater(seen, 15)

    def test_what_errors_mean(self):
        code = lambda text: yfme_service.classify_error(Exception(text))['code']  # noqa: E731
        self.assertEqual(code('ERROR: [Instagram] x: Requested content is not available, rate-limit reached or '
                              'login required. Use --cookies, --cookies-from-browser'), 'login')
        # The hint about cookies at the end is no reason to ask for a sign-in.
        self.assertEqual(code('[x] 1: Video not available. Use --cookies-from-browser for it'), 'unavailable')
        self.assertEqual(code('This video is DRM protected'), 'protected')
        self.assertEqual(code('<urlopen error timed out>'), 'network')
        self.assertEqual(code("Unable to extract video data; please report this issue on GitHub"), 'failed')

    def test_known_sites(self):
        self.assertTrue(yfme_service.known('https://www.instagram.com/reel/Cxyzreel001/'))
        self.assertFalse(yfme_service.known('https://news.example/harbour'))


class SignInsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.svc = yfme_service.Service(self.tmp)

    def test_the_cookie_file_is_read_and_never_written(self):
        from yt_dlp import YoutubeDL
        path = os.path.join(self.tmp, 'cookies.txt')
        text = ('# Netscape HTTP Cookie File\n'
                '.example.com\tTRUE\t/\tTRUE\t4000000000\tsessionid\tsecret\n')
        Path(path).write_text(text)
        with YoutubeDL(self.svc._ydl_params(yfme_service._Notes(), path)) as ydl:
            self.assertEqual([c.value for c in ydl.cookiejar], ['secret'])
            os.remove(path)
        self.assertFalse(os.path.exists(path), 'signing out meanwhile stays signed out')

    def test_the_browser_answers_with_names_of_sites_only(self):
        from http.cookiejar import Cookie, CookieJar
        jar = CookieJar()
        for domain, name, expires in (('.instagram.com', 'sessionid', 4e9), ('.x.com', 'auth_token', 1.0),
                                      ('.notinstagram.com', 'ds_user_id', 4e9), ('.facebook.com', 'c_user', 4e9)):
            jar.set_cookie(Cookie(0, name, 'secret', None, False, domain, True, True, '/', True, True, expires,
                                  False, None, None, {}))
        sites = {'instagram': {'domains': ['instagram.com'], 'proof': [['sessionid']]},
                 'both': {'domains': ['instagram.com'], 'proof': [['sessionid', 'ds_user_id']]},
                 'x': {'domains': ['x.com', 'twitter.com'], 'proof': [['auth_token']]},
                 'facebook': {'domains': ['facebook.com'], 'proof': [['nothing'], ['c_user']]}}
        with mock.patch('yt_dlp.cookies.extract_cookies_from_browser', return_value=jar):
            out = self.svc.signed('firefox', sites)
        self.assertEqual(out, ['instagram', 'facebook'])


class NewerTest(unittest.TestCase):
    """A newer yt-dlp: checked, unpacked, started, and given back if it does not start."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.svc = yfme_service.Service(str(self.tmp / 'data'))
        self.addCleanup(self.svc.use, None)

    def wheel(self, files: dict) -> dict:
        path = self.tmp / f'{len(list(self.tmp.iterdir()))}.whl'
        with zipfile.ZipFile(path, 'w') as z:
            for name, text in files.items():
                z.writestr(name, text)
        return {'path': str(path), 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}

    def copy_of_real(self) -> str:
        import yt_dlp
        to = self.tmp / '2099.01.01'
        shutil.copytree(Path(yt_dlp.__file__).parent, to / 'yt_dlp', ignore=shutil.ignore_patterns('__pycache__'))
        version = to / 'yt_dlp' / 'version.py'
        version.write_text(version.read_text().replace(yt_dlp.version.__version__, '2099.01.01'))
        return str(to)

    def test_a_wrong_hash_is_refused(self):
        w = self.wheel({'yt_dlp/__init__.py': 'x = 1'})
        to = self.tmp / 'new'
        for bad in ('0' * 64, '', None):
            with self.assertRaises(yfme_service.Refused) as r:
                self.svc.unpack([w, w | {'sha256': bad}], str(to))
            self.assertEqual(r.exception.code, 'wrong_hash')
            self.assertFalse(to.exists())
        self.assertTrue(self.svc.unpack([w], str(to)))
        self.assertEqual((to / 'yt_dlp' / '__init__.py').read_text(), 'x = 1')

    def test_a_wheel_cannot_write_outside_its_folder(self):
        for name in ('../out.py', '/tmp/out.py', 'a/../../out.py', 'C:/out.py', '..\\out.py'):
            w = self.wheel({name: 'x'})
            with self.assertRaises(yfme_service.Refused) as r:
                self.svc.unpack([w], str(self.tmp / 'new'))
            self.assertEqual(r.exception.code, 'damaged')
        self.assertFalse((self.tmp / 'new').exists())

    def test_a_newer_one_is_used_and_given_back(self):
        old = self.svc.info()
        self.assertFalse(old['newer'])
        got = self.svc.use(self.copy_of_real())
        self.assertEqual((got['ytdlp'], got['newer'], got['js']), ('2099.01.01', True, True))
        self.assertEqual(self.svc.use(None), old)

    def test_an_app_with_a_newer_one_uses_its_own(self):
        newer = self.copy_of_real()
        data = str(self.tmp / 'data')
        try:
            self.assertTrue(yfme_service.Service(data, newer=newer).info()['newer'])
        finally:
            self.svc.folder = newer
            old = self.svc.use(None)
        version = Path(newer) / 'yt_dlp' / 'version.py'
        version.write_text(version.read_text().replace('2099.01.01', '2020.1.1'))
        self.assertEqual(yfme_service.Service(data, newer=newer).info(), old)

    def test_the_version_is_known_without_starting_it(self):
        import yt_dlp
        now = tuple(int(n) for n in yt_dlp.version.__version__.split('.'))
        self.assertEqual(yfme_service._numbers(None), now)
        packed = self.tmp / 'site.zip'
        with zipfile.ZipFile(packed, 'w') as z:
            z.writestr('yt_dlp/__init__.py', 'raise RuntimeError("not to be started")')
            z.writestr('yt_dlp/version.py', "__version__ = '2099.02.03'")
        self.assertEqual(yfme_service._numbers(str(packed)), (2099, 2, 3))
        self.assertEqual(yfme_service._numbers(str(self.tmp / 'nothing')), ())

    def test_one_that_does_not_start_changes_nothing(self):
        old = self.svc.info()
        for code in ('raise RuntimeError("no")', 'import nothing_like_this', 'def broken(:', 'import sys; sys.exit(3)', ''):
            folder = self.tmp / f'bad{len(list(self.tmp.iterdir()))}'
            (folder / 'yt_dlp').mkdir(parents=True)
            (folder / 'yt_dlp' / '__init__.py').write_text(code)
            with self.assertRaises(yfme_service.Refused) as r:
                self.svc.use(str(folder))
            self.assertEqual(r.exception.code, 'does_not_start')
            self.assertEqual(self.svc.info(), old)
            self.assertNotIn(str(folder), sys.path)
            again = yfme_service.Service(str(self.tmp / 'data'), newer=str(folder))
            self.assertEqual(again.info(), old)

    def test_it_waits_for_a_look_that_goes_on(self):
        with self.svc._working():
            with self.assertRaises(yfme_service.Refused) as r:
                self.svc.use(None, wait=0.05)
            self.assertEqual(r.exception.code, 'busy')


class OfflineTest(unittest.TestCase):
    def test_nothing_is_asked_while_offline(self):
        tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, tmp)
        with mock.patch.dict(os.environ, {'YFME_OFFLINE': '1'}):
            svc = yfme_service.Service(tmp)
            for ask in (lambda: svc.probe('https://www.example.com/a'),
                        lambda: svc.download({'url': 'https://www.example.com/a', 'dir': tmp}, None)):
                with self.assertRaises(yfme_service.Refused) as r:
                    ask()
                self.assertEqual(r.exception.code, 'network')


if __name__ == '__main__':
    unittest.main()
