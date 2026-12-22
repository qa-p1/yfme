"""Link extraction for yfdm, built on yt-dlp.

Wire protocol (one JSON object per line, UTF-8):

  app -> service   {"op": "hello", "token": "..."}            (first line)
  app -> service   {"id": "a1", "op": "probe", "url": "..."}
  service -> app   {"re": "a1", "ok": true, "result": {...}}
  service -> app   {"re": "a1", "ok": false, "error": {"code": "...", "message": "..."}}
  service -> app   {"re": "a1", "event": "progress", ...}       (downloads)
  service -> app   {"id": "s1", "op": "js", "script": "..."}    (needs a JS engine)
  app -> service   {"re": "s1", "ok": true, "result": "<stdout>"}
"""
from __future__ import annotations

import hmac
import itertools
import json
import os
import shutil
import socket
import threading
import traceback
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
        bridge.send({'re': rid, 'ok': False, 'error': classify_error(e)})
    finally:
        _local.bridge = None


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------

_ERROR_RULES = [
    ('login', ('sign in', 'log in', 'login', 'logged-in', 'cookies', 'private', 'members-only',
               'age-restricted', 'confirm your age', 'inappropriate for some users', 'rate-limit',
               'not a bot')),
    ('geo', ('not available in your country', 'geo restrict', 'geo-restrict', 'your location')),
    ('unavailable', ('video unavailable', 'has been removed', 'does not exist', 'no longer available',
                     'deleted', 'not found', 'http error 404', 'premieres in', 'this live event')),
    ('unsupported', ('unsupported url', 'no video formats found', 'no media found',
                     'unable to extract', 'no video could be found')),
    ('network', ('timed out', 'temporary failure', 'name or service not known', 'connection',
                 'network is unreachable', 'ssl', 'getaddrinfo')),
]


def classify_error(e: BaseException) -> dict:
    text = str(e)
    low = text.lower()
    for code, needles in _ERROR_RULES:
        if any(n in low for n in needles):
            return {'code': code, 'message': _clean(text)}
    return {'code': 'failed', 'message': _clean(text)}


def _clean(text: str) -> str:
    text = text.replace('ERROR: ', '').strip()
    # yt-dlp appends bug-report boilerplate; the app never shows it, but keep logs short.
    cut = text.find('; please report this issue')
    return text[:cut] if cut > 0 else text[:500]


# ---------------------------------------------------------------------------
# JS challenge provider (YouTube): solved by the app's embedded QuickJS
# ---------------------------------------------------------------------------

_JCP_REGISTERED = False


def register_js_provider() -> bool:
    """Teach yt-dlp to run its JS challenge solver through the app."""
    global _JCP_REGISTERED
    if _JCP_REGISTERED:
        return True
    try:
        from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
        from yt_dlp.extractor.youtube.jsc.provider import register_preference, register_provider
        from yt_dlp.utils._jsruntime import JsRuntimeInfo
    except Exception:  # yt-dlp layout changed; YouTube falls back to formats without JS
        return False

    class YfdmJCP(EJSBaseJCP):
        PROVIDER_NAME = 'yfdm'
        JS_RUNTIME_NAME = 'yfdm-quickjs'
        PROVIDER_VERSION = '1.0.0'
        BUG_REPORT_LOCATION = 'https://github.com/qa-p1/yfdm00/issues'

        @property
        def runtime_info(self):
            return JsRuntimeInfo('quickjs-ng', 'yfdm', '0.12.0', (0, 12, 0))

        def is_available(self, /) -> bool:
            return current_bridge() is not None and self._available

        def _run_js_runtime(self, stdin: str, /) -> str:
            bridge = current_bridge()
            if bridge is None:
                raise RuntimeError('no JS engine connected')
            return bridge.ask('js', timeout=90, script=stdin)

    register_provider(YfdmJCP)

    @register_preference(YfdmJCP)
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


class _QuietLogger:
    def debug(self, msg):
        pass

    info = warning = debug

    def error(self, msg):
        pass


class Service:
    def __init__(self, data_dir: str):
        self.data_dir = data_dir
        os.makedirs(os.path.join(data_dir, 'cache'), exist_ok=True)
        self.has_ffmpeg = shutil.which('ffmpeg') is not None
        self._cancel: dict[str, threading.Event] = {}
        self.js_ready = register_js_provider()

    def info(self) -> dict:
        try:
            import yt_dlp
            version = yt_dlp.version.__version__
        except Exception:
            version = None
        return {'ytdlp': version, 'ffmpeg': self.has_ffmpeg, 'js': self.js_ready}

    def dispatch(self, msg: dict, bridge: Bridge):
        op = msg.get('op')
        if op == 'probe':
            return self.probe(str(msg['url']), cookies=msg.get('cookies'), browser=msg.get('browser'))
        if op == 'download':
            return self.download(msg, bridge)
        if op == 'cancel':
            ev = self._cancel.get(str(msg.get('target')))
            if ev:
                ev.set()
            return True
        if op == 'ping':
            return 'pong'
        raise ValueError(f'unknown op {op!r}')

    # -- probing ------------------------------------------------------------

    def _ydl_params(self, cookies: str | None = None, browser: str | None = None, **extra) -> dict:
        params = {
            'quiet': True,
            'no_warnings': True,
            'noprogress': True,
            'logger': _QuietLogger(),
            'skip_download': True,
            'noplaylist': True,
            'extract_flat': 'in_playlist',
            'playlistend': 300,
            'socket_timeout': 20,
            'retries': 2,
            'cachedir': os.path.join(self.data_dir, 'cache'),
            'check_formats': False,
        }
        if cookies and os.path.exists(cookies):
            params['cookiefile'] = cookies
        if browser:
            # Desktop only: borrow the sign-in from the user's own browser.
            params['cookiesfrombrowser'] = (browser,)
        params.update(extra)
        return params

    def probe(self, url: str, cookies: str | None = None, browser: str | None = None) -> dict:
        from yt_dlp import YoutubeDL

        with YoutubeDL(self._ydl_params(cookies, browser)) as ydl:
            info = ydl.extract_info(url, download=False)
            info = ydl.sanitize_info(info)
        return normalize(info)

    # -- downloading (fallback for protocols the app engine does not speak) --

    def download(self, msg: dict, bridge: Bridge) -> dict:
        from yt_dlp import YoutubeDL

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
        stem = str(msg.get('stem') or '%(title).150B')
        params = self._ydl_params(
            msg.get('cookies'),
            msg.get('browser'),
            skip_download=False,
            format=str(msg.get('format') or 'best'),
            outtmpl={'default': os.path.join(out_dir, stem + '.%(ext)s')},
            progress_hooks=[hook],
            concurrent_fragment_downloads=4,
            overwrites=False,
            continuedl=True,
            restrictfilenames=False,
            windowsfilenames=True,
            extract_flat=False,
        )
        audio = msg.get('audio_format')
        if audio and self.has_ffmpeg:
            params['postprocessors'] = [{
                'key': 'FFmpegExtractAudio', 'preferredcodec': audio, 'preferredquality': '0'}]
        elif self.has_ffmpeg:
            params['merge_output_format'] = msg.get('merge_ext') or 'mp4'
        try:
            with YoutubeDL(params) as ydl:
                info = ydl.extract_info(str(msg['url']), download=True)
                info = ydl.sanitize_info(info)
                path = None
                for item in info.get('requested_downloads') or []:
                    path = item.get('filepath') or path
                return {'path': path or ydl.prepare_filename(info)}
        except KeyboardInterrupt:
            raise RuntimeError('cancelled')
        finally:
            self._cancel.pop(key, None)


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


def _best_thumbnail(info: dict) -> str | None:
    thumbs = [t for t in (info.get('thumbnails') or []) if t.get('url')]
    if thumbs:
        def score(t):
            return ((t.get('preference') or 0), (t.get('width') or 0) * (t.get('height') or 0))
        # Avoid webp-only giants when a jpg of similar size exists; Flutter decodes both.
        return max(thumbs, key=score)['url']
    return info.get('thumbnail')


def normalize(info: dict) -> dict:
    kind = info.get('_type') or 'video'
    base = {
        'title': info.get('title') or info.get('fulltitle') or info.get('id') or 'Untitled',
        'uploader': info.get('uploader') or info.get('channel') or info.get('creator'),
        'site': info.get('extractor_key') or info.get('ie_key') or info.get('extractor'),
        'webpage_url': info.get('webpage_url') or info.get('original_url') or info.get('url'),
        'thumbnail': _best_thumbnail(info),
        'duration': info.get('duration'),
        'is_live': bool(info.get('is_live')),
    }
    if kind in ('playlist', 'multi_video'):
        entries = []
        for e in info.get('entries') or []:
            if not e:
                continue
            entries.append({
                'title': e.get('title') or e.get('id') or 'Untitled',
                'url': e.get('webpage_url') or e.get('url') or e.get('original_url'),
                'thumbnail': _best_thumbnail(e),
                'duration': e.get('duration'),
                'uploader': e.get('uploader') or e.get('channel'),
            })
        base.update(kind='playlist', entries=[e for e in entries if e['url']])
        return base

    if kind == 'url' and info.get('url') and not info.get('formats'):
        base.update(kind='redirect', target=info['url'])
        return base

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
    base.update(kind='media', formats=out)
    return base
