"""Link extraction for yfme, built on yt-dlp.

Wire protocol (one JSON object per line, UTF-8):

  app -> service   {"op": "hello", "token": "..."}            (first line)
  app -> service   {"id": "a1", "op": "probe", "url": "..."}
  service -> app   {"re": "a1", "ok": true, "result": {...}}
  service -> app   {"re": "a1", "ok": false, "error": {"code": "...", "message": "..."}}
  service -> app   {"re": "a1", "event": "progress", ...}       (downloads)
  service -> app   {"id": "s1", "op": "js", "script": "..."}    (needs a JS engine)
  app -> service   {"re": "s1", "ok": true, "result": "<stdout>"}

Other questions: download, cancel, unpack, use, signed, ping. What a site says in an error is handed on, but
never written to a log: it can hold links.
"""
from __future__ import annotations

import contextlib
import datetime
import hashlib
import hmac
import importlib
import importlib.machinery
import importlib.util
import io
import ipaddress
import itertools
import json
import os
import shutil
import socket
import sys
import threading
import time
import urllib.parse
import zipfile
import zipimport
from concurrent.futures import Future

_local = threading.local()

# ---------------------------------------------------------------------------
# Connection handling
# ---------------------------------------------------------------------------


class Bridge:
    """One app connection: send lines, and ask the app for things."""

    _ids = itertools.count(1)

    def __init__(self, conn: socket.socket):
        self.conn = conn
        self._wlock = threading.Lock()
        self._pending: dict[str, Future] = {}
        self._plock = threading.Lock()

    def send(self, obj: dict) -> None:
        data = (json.dumps(obj, ensure_ascii=False, separators=(',', ':')) + '\n').encode('utf-8')
        with self._wlock:
            self.conn.sendall(data)

    def ask(self, op: str, timeout: float = 120, **payload):
        rid = f's{next(self._ids)}'
        fut: Future = Future()
        with self._plock:
            self._pending[rid] = fut
        try:
            self.send({'id': rid, 'op': op, **payload})
            msg = fut.result(timeout=timeout)
        finally:
            with self._plock:
                self._pending.pop(rid, None)
        if not msg.get('ok'):
            raise RuntimeError((msg.get('error') or {}).get('message') or f'{op} failed')
        return msg.get('result')

    def resolve(self, msg: dict) -> None:
        with self._plock:
            fut = self._pending.get(msg.get('re'))
        if fut and not fut.done():
            fut.set_result(msg)

    def fail_all(self) -> None:
        with self._plock:
            for fut in self._pending.values():
                if not fut.done():
                    fut.set_result({'ok': False, 'error': {'message': 'connection closed'}})


def current_bridge() -> Bridge | None:
    return getattr(_local, 'bridge', None)


def serve_connection(conn: socket.socket, token: str, service: 'Service') -> None:
    bridge = Bridge(conn)
    reader = conn.makefile('r', encoding='utf-8', newline='\n')
    try:
        first = reader.readline()
        try:
            hello = json.loads(first)
        except ValueError:
            return
        if hello.get('op') != 'hello' or not hmac.compare_digest(str(hello.get('token', '')), token):
            return
        bridge.send({'re': hello.get('id'), 'ok': True, 'result': service.info()})
        for line in reader:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if 're' in msg:
                bridge.resolve(msg)
            elif 'op' in msg:
                threading.Thread(target=_handle, args=(bridge, service, msg), daemon=True).start()
    except OSError:
        pass
    finally:
        bridge.fail_all()
        try:
            conn.close()
        except OSError:
            pass


def _handle(bridge: Bridge, service: 'Service', msg: dict) -> None:
    _local.bridge = bridge
    rid = msg.get('id')
    try:
        result = service.dispatch(msg, bridge)
        bridge.send({'re': rid, 'ok': True, 'result': result})
    except Exception as e:  # noqa: BLE001 - every failure goes back to the app
        error = classify_error(e)
        if msg.get('op') == 'probe':
            error['known'] = known(str(msg.get('url')))
        with contextlib.suppress(OSError):
            bridge.send({'re': rid, 'ok': False, 'error': error})
    finally:
        _local.bridge = None


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------


class Refused(Exception):
    """A failure that already knows its code."""

    def __init__(self, code: str, message: str = ''):
        super().__init__(message or code)
        self.code = code


_ERROR_RULES = [
    ('protected', ('drm protected', 'drm-protected', 'is drm', 'use drm', 'uses drm')),
    ('login', ('sign in', 'log in', 'login', 'logged-in', 'logged in', 'cookies', 'private', 'members-only',
               'age-restricted', 'confirm your age', 'inappropriate for some users', 'rate-limit',
               'not a bot', 'only available for registered users', 'followers')),
    ('geo', ('not available in your country', 'geo restrict', 'geo-restrict', 'your location',
             'from your location')),
    ('unavailable', ('video unavailable', 'has been removed', 'does not exist', 'no longer available',
                     'deleted', 'not found', 'http error 404', 'http error 410', 'premieres in',
                     'this live event', 'video not available', 'is not available', 'been terminated')),
    ('unsupported', ('unsupported url', 'no video formats found', 'no media found',
                     'no video could be found', 'there is no video', 'no video in this', 'not a video')),
    ('network', ('timed out', 'temporary failure', 'name or service not known', 'connection',
                 'network is unreachable', 'ssl', 'getaddrinfo', 'no route to host')),
]


def classify_error(e: BaseException) -> dict:
    text = _clean(str(e))
    if isinstance(e, Refused):
        return {'code': e.code, 'message': text}
    low = text.lower()
    for code, needles in _ERROR_RULES:
        if any(n in low for n in needles):
            return {'code': code, 'message': text}
    return {'code': 'failed', 'message': text}


def _clean(text: str) -> str:
    text = text.replace('ERROR: ', '').strip()
    # yt-dlp adds how to report a bug to it, and hints for its command line with words such as "cookies".
    for mark in ('; please report this issue', '. Use --cookies', '. See  https://github.com/yt-dlp'):
        cut = text.find(mark)
        if cut > 0:
            text = text[:cut]
    return text[:500]


def known(url: str) -> bool:
    """Is there code for this very site, or would yt-dlp only look through the page?"""
    try:
        from yt_dlp.extractor import gen_extractor_classes
        return any(ie.suitable(url) and ie.IE_NAME != 'generic' for ie in gen_extractor_classes())
    except Exception:  # noqa: BLE001 - only a hint for the app
        return False


# ---------------------------------------------------------------------------
# JS challenge provider (YouTube): solved by the app's embedded QuickJS
# ---------------------------------------------------------------------------

_JCP_REGISTERED = False


def register_js_provider(again: bool = False) -> bool:
    """Teach yt-dlp to run its JS challenge solver through the app. `again` after another yt-dlp was loaded."""
    global _JCP_REGISTERED
    if _JCP_REGISTERED and not again:
        return True
    _JCP_REGISTERED = False
    try:
        from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
        from yt_dlp.extractor.youtube.jsc.provider import register_preference, register_provider
        from yt_dlp.utils._jsruntime import JsRuntimeInfo
    except Exception:  # yt-dlp layout changed; YouTube falls back to formats without JS
        return False

    class YfmeJCP(EJSBaseJCP):
        PROVIDER_NAME = 'yfme'
        JS_RUNTIME_NAME = 'yfme-quickjs'
        PROVIDER_VERSION = '1.0.0'
        BUG_REPORT_LOCATION = 'https://github.com/qa-p1/yfme/issues'

        @property
        def runtime_info(self):
            return JsRuntimeInfo('quickjs-ng', 'yfme', '0.12.0', (0, 12, 0))

        def is_available(self, /) -> bool:
            return current_bridge() is not None and self._available

        def _run_js_runtime(self, stdin: str, /) -> str:
            bridge = current_bridge()
            if bridge is None:
                raise RuntimeError('no JS engine connected')
            return bridge.ask('js', timeout=90, script=stdin)

    register_provider(YfmeJCP)

    @register_preference(YfmeJCP)
    def _prefer(provider, requests) -> int:
        return 10_000

    _JCP_REGISTERED = True
    return True


# ---------------------------------------------------------------------------
# Service
# ---------------------------------------------------------------------------

_FORMAT_KEYS = (
    'format_id', 'ext', 'protocol', 'url', 'manifest_url', 'vcodec', 'acodec', 'width', 'height',
    'fps', 'tbr', 'abr', 'vbr', 'asr', 'filesize', 'filesize_approx', 'container', 'format_note',
    'language', 'dynamic_range', 'audio_channels', 'fragment_base_url', 'quality', 'source_preference',
    'has_drm',
)


class _Notes:
    """Nothing is printed. Warnings are kept for one question: they say why there is nothing to save."""

    def __init__(self):
        self.warnings: list[str] = []

    def debug(self, msg):
        pass

    info = error = debug

    def warning(self, msg):
        self.warnings.append(str(msg))


_OURS = ('yt_dlp', 'yt_dlp_ejs', 'yt_dlp_plugins')
_LARGEST_WHEEL = 200 * 1024 * 1024


def _files(folder: str):
    kinds = importlib.machinery
    return kinds.FileFinder(folder, (kinds.SourceFileLoader, kinds.SOURCE_SUFFIXES),
                            (kinds.SourcelessFileLoader, kinds.BYTECODE_SUFFIXES)).find_spec('version').loader


def _numbers(folder: str | None) -> tuple[int, ...]:
    """The version of the yt-dlp in `folder`, or of the one in the app, without starting it. Empty if it cannot
    be told."""
    with contextlib.suppress(Exception):
        home = (os.path.join(folder, 'yt_dlp') if folder
                else next(iter(importlib.util.find_spec('yt_dlp').submodule_search_locations)))
        # On Android the packages are in a zip.
        find = zipimport.zipimporter if '.zip' in home and not os.path.isdir(home) else _files
        about: dict = {}
        exec(find(home).get_code('version'), about)
        return tuple(int(n) for n in about['__version__'].split('.'))
    return ()


def _offline(url: str) -> bool:
    return (os.environ.get('YFME_OFFLINE') == '1'
            and urllib.parse.urlsplit(url).hostname not in ('127.0.0.1', 'localhost'))


def _at_home(address: str) -> bool:
    """Of this device or of the home network, or another address that no site on the internet has."""
    try:
        ip = ipaddress.ip_address(address.split('%')[0])
    except ValueError:
        return False
    ip = getattr(ip, 'ipv4_mapped', None) or ip
    return not ip.is_global or ip.is_multicast


_ask_name = socket.getaddrinfo


def _guarded(host, *a, **k):
    """While a link is looked at, a page may not lead yfme to the router or to this device. The link itself may: the person
    dropped it."""
    found = _ask_name(host, *a, **k)
    link = getattr(_local, 'link', None)
    name = host.decode('ascii', 'replace') if isinstance(host, bytes) else host
    if link is None or name == link or not name or _is_proxy(name):
        return found
    good = [f for f in found if not _at_home(f[4][0])]
    if not good:
        raise socket.gaierror(socket.EAI_NONAME, 'not on the internet')
    return good


def _is_proxy(name: str) -> bool:
    import urllib.request
    return any(urllib.parse.urlsplit(p if '://' in p else '//' + p).hostname == name
               for p in urllib.request.getproxies().values())


@contextlib.contextmanager
def _only_there(url: str):
    """The names that are asked for on this thread belong to a link."""
    socket.getaddrinfo = _guarded
    _local.link = urllib.parse.urlsplit(url).hostname or ''
    try:
        yield
    finally:
        _local.link = None


def _reach(url: str | None) -> bool:
    """Whether what a site named may be asked for at all."""
    parts = urllib.parse.urlsplit(url or '')
    if parts.scheme not in ('http', 'https') or not parts.hostname:
        return False
    if parts.hostname == getattr(_local, 'link', None):
        return True
    try:
        return not all(_at_home(f[4][0]) for f in _ask_name(parts.hostname, None))
    except (OSError, UnicodeError):
        # A name that nobody knows leads nowhere. Behind a proxy only that one knows names.
        return True


class Service:
    def __init__(self, data_dir: str, newer: str | None = None):
        self.data_dir = data_dir
        os.makedirs(os.path.join(data_dir, 'cache'), exist_ok=True)
        # Code that somebody put into yt-dlp's own plugin folders is not ours to run.
        os.environ['YTDLP_NO_PLUGINS'] = '1'
        self.ffmpeg = os.environ.get('YFME_FFMPEG') or shutil.which('ffmpeg')
        self._cancel: dict[str, threading.Event] = {}
        self._gate = threading.Condition()
        self._busy = 0
        self.folder: str | None = None
        self.js_ready = False
        # An update of the app can bring a newer yt-dlp than the one that was unpacked before.
        if newer and _numbers(newer) >= _numbers(None):
            with contextlib.suppress(Exception):
                self.use(newer)
        if not self.folder:
            self.js_ready = register_js_provider()

    def info(self) -> dict:
        try:
            import yt_dlp
            version = yt_dlp.version.__version__
        except Exception:  # noqa: BLE001
            version = None
        return {'ytdlp': version, 'ffmpeg': bool(self.ffmpeg), 'js': self.js_ready,
                'newer': self.folder is not None}

    def dispatch(self, msg: dict, bridge: Bridge):
        op = msg.get('op')
        if op == 'probe':
            with self._working():
                return self.probe(str(msg['url']), cookies=msg.get('cookies'), browser=msg.get('browser'))
        if op == 'download':
            with self._working():
                return self.download(msg, bridge)
        if op == 'cancel':
            ev = self._cancel.get(str(msg.get('target')))
            if ev:
                ev.set()
            return True
        if op == 'unpack':
            return self.unpack(msg.get('wheels') or [], str(msg['to']))
        if op == 'use':
            return self.use(msg.get('folder'))
        if op == 'signed':
            with self._working():
                return self.signed(str(msg['browser']), msg.get('sites') or {})
        if op == 'ping':
            return 'pong'
        raise ValueError(f'unknown op {op!r}')

    # -- a newer yt-dlp -------------------------------------------------------

    @contextlib.contextmanager
    def _working(self):
        with self._gate:
            self._busy += 1
        try:
            yield
        finally:
            with self._gate:
                self._busy -= 1
                self._gate.notify_all()

    def unpack(self, wheels: list[dict], to: str) -> bool:
        """Checks every wheel against the hash that the package index gave, then unpacks them all into `to`."""
        for w in wheels:
            digest = hashlib.sha256()
            with open(w['path'], 'rb') as f:
                while block := f.read(1 << 20):
                    digest.update(block)
            if not hmac.compare_digest(digest.hexdigest(), str(w.get('sha256') or '').lower()):
                raise Refused('wrong_hash')
        tmp = to + '.part'
        shutil.rmtree(tmp, ignore_errors=True)
        os.makedirs(tmp)
        try:
            for w in wheels:
                with zipfile.ZipFile(w['path']) as z:
                    if sum(i.file_size for i in z.infolist()) > _LARGEST_WHEEL:
                        raise Refused('damaged')
                    for name in z.namelist():
                        parts = name.replace('\\', '/').split('/')
                        if name.startswith('/') or ':' in name or '..' in parts:
                            raise Refused('damaged')
                    z.extractall(tmp)
            shutil.rmtree(to, ignore_errors=True)
            os.replace(tmp, to)
        except zipfile.BadZipFile:
            raise Refused('damaged') from None
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        return True

    def use(self, folder: str | None, wait: float = 60) -> dict:
        """Loads yt-dlp from `folder`, or the one in the app. If it does not start, the one before stays."""
        with self._gate:
            end = time.monotonic() + wait
            while self._busy:
                if not self._gate.wait(max(0.0, end - time.monotonic())) and time.monotonic() >= end:
                    raise Refused('busy')
            before = self.folder
            try:
                self._load(folder)
            except BaseException as e:  # noqa: BLE001 - a broken package can raise anything
                self._load(before)
                raise Refused('does_not_start') from e
            return self.info()

    def _load(self, folder: str | None) -> None:
        for name in [n for n in sys.modules if n.split('.')[0] in _OURS]:
            del sys.modules[name]
        sys.meta_path[:] = [f for f in sys.meta_path if type(f).__module__.split('.')[0] not in _OURS]
        if self.folder in sys.path:
            sys.path.remove(self.folder)
        self.folder = None
        if folder:
            sys.path.insert(0, folder)
            self.folder = folder
        importlib.invalidate_caches()
        self.js_ready = register_js_provider(again=True)
        if not folder:
            return
        import yt_dlp
        if not os.path.abspath(yt_dlp.__file__).startswith(os.path.abspath(folder) + os.sep):
            raise ImportError('it is not in that folder')
        with yt_dlp.YoutubeDL(self._ydl_params(_Notes())):
            pass
        for url in ('https://www.youtube.com/watch?v=jNQXAC9IVRw', 'https://www.instagram.com/reel/Cabcdefghij/'):
            if not known(url):
                raise ImportError('it does not know the sites')

    # -- sign-ins of the person's own browser -----------------------------------

    def signed(self, browser: str, sites: dict) -> list[str]:
        """Which sites that browser is signed in to. Only their names leave this function, never a cookie."""
        from yt_dlp.cookies import extract_cookies_from_browser
        jar = extract_cookies_from_browser(browser, logger=_BrowserNotes())
        now = time.time()
        have = {}
        for c in jar:
            if c.value and not (c.expires and c.expires < now):
                have.setdefault(c.name, []).append(c.domain.lstrip('.'))
        out = []
        for site, want in sites.items():
            def there(name, want=want):
                return any(d == w or d.endswith('.' + w) for d in have.get(name, []) for w in want['domains'])
            if any(all(there(n) for n in names) for names in want['proof']):
                out.append(site)
        return out

    # -- probing ------------------------------------------------------------

    def _ydl_params(self, notes: _Notes, cookies: str | None = None, browser: str | None = None, **extra) -> dict:
        params = {
            'quiet': True,
            'no_warnings': True,
            'noprogress': True,
            'logger': notes,
            'skip_download': True,
            'noplaylist': True,
            'extract_flat': 'in_playlist',
            'playlistend': 100,
            'socket_timeout': 20,
            'retries': 2,
            'cachedir': os.path.join(self.data_dir, 'cache'),
            'check_formats': False,
            # A post can hold pictures beside its videos. They come without formats.
            'ignore_no_formats_error': True,
        }
        if self.ffmpeg:
            params['ffmpeg_location'] = self.ffmpeg
        if cookies and os.path.exists(cookies):
            # Handed over as text: yt-dlp writes its cookies back to a file it was given, and that could bring
            # back a sign-in that was signed out of meanwhile.
            with open(cookies, encoding='utf-8') as f:
                params['cookiefile'] = io.StringIO(f.read())
        if browser:
            params['cookiesfrombrowser'] = (browser,)
        params.update(extra)
        return params

    def probe(self, url: str, cookies: str | None = None, browser: str | None = None) -> dict:
        from yt_dlp import YoutubeDL

        if _offline(url):
            raise Refused('network', 'offline')
        notes = _Notes()
        with _only_there(url):
            with YoutubeDL(self._ydl_params(notes, cookies, browser)) as ydl:
                info = ydl.extract_info(url, download=False)
                info = ydl.sanitize_info(info)
            return _reachable(answer(info, notes.warnings))

    # -- downloading (fallback for protocols the app engine does not speak) --

    def download(self, msg: dict, bridge: Bridge) -> dict:
        from yt_dlp import YoutubeDL

        if _offline(str(msg['url'])):
            raise Refused('network', 'offline')
        rid = str(msg.get('id'))
        key = str(msg.get('job') or rid)
        cancel = threading.Event()
        self._cancel[key] = cancel

        def hook(d):
            if cancel.is_set():
                raise KeyboardInterrupt('cancelled')
            if d.get('status') == 'downloading':
                bridge.send({
                    're': rid, 'event': 'progress',
                    'done': d.get('downloaded_bytes') or 0,
                    'total': d.get('total_bytes') or d.get('total_bytes_estimate') or 0,
                    'speed': d.get('speed') or 0,
                })

        out_dir = str(msg['dir'])
        # The name is the app's own and safe. A `%` in it would be read as a field.
        stem = str(msg.get('stem') or 'video').replace('%', '%%')
        params = self._ydl_params(
            _Notes(),
            msg.get('cookies'),
            msg.get('browser'),
            skip_download=False,
            format=str(msg.get('format') or 'best'),
            outtmpl={'default': os.path.join(out_dir.replace('%', '%%'), stem + '.%(ext)s')},
            progress_hooks=[hook],
            concurrent_fragment_downloads=4,
            overwrites=False,
            continuedl=True,
            restrictfilenames=False,
            windowsfilenames=True,
            extract_flat=False,
            ignore_no_formats_error=False,
        )
        if self.ffmpeg:
            params['merge_output_format'] = 'mp4/mkv'
        try:
            with _only_there(str(msg['url'])), YoutubeDL(params) as ydl:
                info = ydl.extract_info(str(msg['url']), download=True)
                info = ydl.sanitize_info(info)
                path = None
                for item in info.get('requested_downloads') or []:
                    path = item.get('filepath') or path
                return {'path': path or ydl.prepare_filename(info)}
        except KeyboardInterrupt:
            raise Refused('cancelled') from None
        finally:
            self._cancel.pop(key, None)


def _reachable(told: dict) -> dict:
    """Without addresses inside the home network that a site gave: the app would ask them for a video or a picture."""
    known: dict[str, bool] = {}

    def ok(url):
        host = urllib.parse.urlsplit(url or '').netloc
        if host not in known:
            known[host] = _reach(url)
        return known[host]

    def clean(part: dict) -> dict:
        if 'pictures' in part:
            part['pictures'] = [p for p in part['pictures'] if ok(p)]
        if 'formats' in part:
            part['formats'] = [f for f in part['formats'] if ok(f['url'])]
        if 'picture' in part and not ok(part['picture'].get('url')):
            del part['picture']
        return part

    clean(told)
    if told.get('kind') == 'media' and not told['formats'] or told.get('kind') == 'redirect' and not ok(told['target']):
        raise Refused('unsupported', 'not on the internet')
    if 'items' in told:
        told['items'] = [i for i in map(clean, told['items']) if i.get('formats') or i.get('picture')]
        if not told['items']:
            raise Refused('unsupported', 'not on the internet')
    return told


class _BrowserNotes:
    def debug(self, message, *a, **k):
        pass

    info = warning = error = debug

    def progress_bar(self):
        return None


def _pick(d: dict, keys) -> dict:
    return {k: d[k] for k in keys if d.get(k) is not None}


def _headers(fmt: dict, info: dict) -> dict:
    headers = dict(info.get('http_headers') or {})
    headers.update(fmt.get('http_headers') or {})
    cookies = cookie_header(fmt.get('cookies') or info.get('cookies'))
    if cookies and 'Cookie' not in headers:
        headers['Cookie'] = cookies
    return headers


_COOKIE_ATTRS = {'domain', 'path', 'secure', 'expires', 'version', 'httponly', 'max-age', 'samesite'}


def cookie_header(value: str | None) -> str | None:
    """yt-dlp lists cookies with their attributes ("a=1; Domain=.x.com; Path=/");
    a request wants just the pairs ("a=1; b=2")."""
    if not value:
        return None
    pairs = []
    for part in value.split(';'):
        part = part.strip()
        if not part:
            continue
        name = part.split('=', 1)[0].strip()
        if name.lower() in _COOKIE_ATTRS:
            continue
        pairs.append(part)
    return '; '.join(pairs) or None


def _pictures(info: dict) -> list[str]:
    """Addresses of the small picture, best first. JPEG goes before WebP, which not every part of yfme reads."""
    thumbs = [t for t in (info.get('thumbnails') or []) if t.get('url')]

    def score(t):
        path = urllib.parse.urlsplit(t['url']).path.lower()
        area = (t.get('width') or 0) * (t.get('height') or 0)
        return (not path.endswith(('.webp', '.avif')), t.get('preference') or 0, area)

    urls = [t['url'] for t in sorted(thumbs, key=score, reverse=True)]
    if info.get('thumbnail'):
        urls.append(info['thumbnail'])
    return list(dict.fromkeys(urls))[:4]


# Sites whose "thumbnails" of a post without a video are the post's own pictures in full size.
_PICTURE_SITES = {'Instagram', 'InstagramStory', 'Pinterest'}
# Sites where people go by their handle.
_HANDLES = {'Instagram': 'channel', 'InstagramStory': 'channel', 'TikTok': 'uploader', 'Twitter': 'uploader_id',
            'Threads': 'uploader_id', 'Bluesky': 'uploader_id'}


def _creator(info: dict, site: str) -> str | None:
    handle = info.get(_HANDLES.get(site, '')) if site in _HANDLES else None
    if handle:
        return '@' + str(handle).lstrip('@')
    for k in ('uploader', 'channel', 'creator', 'artist', 'uploader_id'):
        if info.get(k):
            return str(info[k])
    return None


def _posted(info: dict) -> str | None:
    if info.get('timestamp'):
        with contextlib.suppress(ValueError, OverflowError, OSError):
            return datetime.datetime.fromtimestamp(info['timestamp'], datetime.timezone.utc).strftime('%Y-%m-%d')
    d = str(info.get('upload_date') or info.get('release_date') or '')
    return f'{d[:4]}-{d[4:6]}-{d[6:]}' if len(d) == 8 and d.isdigit() else None


def _about(info: dict) -> dict:
    site = info.get('extractor_key') or info.get('ie_key') or info.get('extractor') or ''
    artists = info.get('artists') or ([info['artist']] if info.get('artist') else [])
    out = {
        'title': info.get('title') or info.get('fulltitle') or info.get('id') or '',
        'caption': info.get('description'),
        'creator': _creator(info, site),
        'site': site,
        'webpage_url': info.get('webpage_url') or info.get('original_url') or info.get('url'),
        'pictures': _pictures(info),
        'duration': info.get('duration'),
        'posted': _posted(info),
        'track': info.get('track'),
        'artist': ', '.join(str(a) for a in artists if a),
        'categories': info.get('categories'),
        'is_live': bool(info.get('is_live')) or info.get('live_status') in ('is_live', 'is_upcoming'),
    }
    return {k: v for k, v in out.items() if v not in (None, '', [], False)}


def _formats(info: dict) -> list[dict]:
    formats = info.get('formats') or ([info] if info.get('url') else [])
    out = []
    for f in formats:
        if not f.get('url') or f.get('has_drm'):
            continue
        proto = f.get('protocol') or 'https'
        if proto.startswith('mhtml'):  # storyboards
            continue
        item = _pick(f, _FORMAT_KEYS)
        item['headers'] = _headers(f, info)
        frags = f.get('fragments')
        if frags and proto in ('http_dash_segments', 'http_dash_segments_generator'):
            item['fragments'] = [_pick(fr, ('url', 'path', 'duration')) for fr in frags]
        out.append(item)
    return out


def _picture(info: dict) -> dict | None:
    """The picture that a post without a video is about."""
    thumbs = [t for t in (info.get('thumbnails') or []) if t.get('url')]
    if not thumbs:
        return {'url': info['thumbnail']} if info.get('thumbnail') else None
    best = max(thumbs, key=lambda t: (t.get('width') or 0) * (t.get('height') or 0))
    return _pick(best, ('url', 'width', 'height')) | {'headers': dict(info.get('http_headers') or {})}


def _is_video_address(url: str | None) -> bool:
    parts = urllib.parse.urlsplit(url or '').path.split('/')
    return any(p in ('reel', 'reels', 'tv', 'video') for p in parts)


def answer(info: dict, warnings=()) -> dict:
    """What the app is told about a link: `media`, `several`, `playlist` or `redirect`. Raises when there is
    nothing, with the reason that yt-dlp gave as a warning."""
    kind = info.get('_type') or 'video'
    base = _about(info)
    if kind in ('playlist', 'multi_video'):
        entries = [e for e in info.get('entries') or [] if e]
        whole = [e for e in entries if e.get('_type') not in ('url', 'url_transparent')]
        if entries and len(whole) == len(entries):
            items = []
            for e in entries:
                item = _about(e) | {'formats': _formats(e)}
                if not item['formats']:
                    del item['formats']
                    picture = _picture(e) if item.get('site') in _PICTURE_SITES else None
                    if not picture:
                        continue
                    item['picture'] = picture
                items.append(item)
            if items:
                first = items[0]
                for k in ('caption', 'creator', 'posted', 'pictures', 'title'):
                    if k not in base and k in first:
                        base[k] = first[k]
                return base | {'kind': 'several', 'items': items}
            raise _why(info, warnings)
        return base | {'kind': 'playlist', 'count': len(entries)}

    if kind in ('url', 'url_transparent') and info.get('url') and not info.get('formats'):
        return base | {'kind': 'redirect', 'target': info['url']}

    formats = _formats(info)
    if formats:
        return base | {'kind': 'media', 'formats': formats}
    if base.get('is_live'):
        raise Refused('unavailable', 'live')
    error = _why(info, warnings)
    if (base.get('site') in _PICTURE_SITES and error.code not in ('login', 'unavailable', 'protected')
            and not _is_video_address(base.get('webpage_url'))):
        picture = _picture(info)
        if picture:
            return base | {'kind': 'several', 'items': [{'picture': picture}]}
    raise error


def _why(info: dict, warnings) -> Refused:
    if any(f.get('has_drm') for f in info.get('formats') or []) or info.get('_has_drm'):
        return Refused('protected')
    for w in reversed(list(warnings)):
        c = classify_error(Exception(w))
        if c['code'] not in ('failed', 'unsupported'):
            return Refused(c['code'], c['message'])
    return Refused('unsupported', 'no media found')
