"""Real-world check: extract real links, download them with the app's engine,
and confirm the result plays (ffprobe). Run in CI where the network is open.

    python e2e_sites.py <path-to-jseval> <path-to-fetch> <out-dir>
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'src'))
import yfme_service  # noqa: E402

JSEVAL, FETCH, OUT = sys.argv[1], sys.argv[2], sys.argv[3]

SITES = [
    ('YouTube video', 'https://www.youtube.com/watch?v=jNQXAC9IVRw', 'video'),
    ('YouTube audio', 'https://www.youtube.com/watch?v=jNQXAC9IVRw', 'audio'),
    ('YouTube Shorts', 'https://www.youtube.com/shorts/ofuq3ZXTlRk', 'video'),
    ('Vimeo', 'https://vimeo.com/76979871', 'video'),
    ('Dailymotion', 'https://www.dailymotion.com/video/x8kr5qx', 'video'),
    ('TED (HLS)', 'https://www.ted.com/talks/dan_dennett_on_our_consciousness', 'video'),
    ('SoundCloud', 'https://soundcloud.com/forss/flickermood', 'audio'),
    ('Bandcamp', 'https://youtube-dl.bandcamp.com/track/youtube-dl-test-song', 'audio'),
    ('Instagram reel', 'https://www.instagram.com/reel/C6Kby09Pq3V/', 'video'),
    ('Reddit', 'https://www.reddit.com/r/videos/comments/6rrwyj/that_small_heart_attack/', 'video'),
    ('X / Twitter', 'https://x.com/NASA/status/1852412340428644773', 'video'),
    ('TikTok', 'https://www.tiktok.com/@scout2015/video/6718335390845095173', 'video'),
    ('Bilibili (joined)', 'https://www.bilibili.com/video/BV1bK411W797', 'video'),
    ('Bilibili audio', 'https://www.bilibili.com/video/BV1bK411W797', 'audio'),
    ('Twitch clip', 'https://clips.twitch.tv/FaintLightGullWholeWheat', 'video'),
    ('Archive.org', 'https://archive.org/details/Cops1922', 'video'),
    ('Generic page', 'https://www.w3schools.com/html/html5_video.asp', 'video'),
    ('Direct file', 'https://www.w3schools.com/html/mov_bbb.mp4', 'video'),
]


class CliBridge:
    """Stands in for the app: solves JS through the engine's QuickJS."""

    def ask(self, op, timeout=120, **payload):
        assert op == 'js'
        r = subprocess.run([JSEVAL], input=payload['script'], capture_output=True, text=True, timeout=timeout)
        if r.returncode:
            raise RuntimeError(r.stderr)
        return r.stdout


def has_video(f):
    return f.get('vcodec') not in ('none',) and not (f.get('vcodec') is None and f.get('ext') in ('m4a', 'mp3', 'opus', 'ogg', 'aac'))


def has_audio(f):
    return f.get('acodec') != 'none'


def proto_kind(f):
    p = f.get('protocol') or 'https'
    if p.startswith('m3u8'):
        return 'hls'
    if p.startswith('http_dash_segments'):
        return 'segments'
    return 'http' if p in ('http', 'https') else None


def part(f):
    k = proto_kind(f)
    d = {'kind': k, 'url': f['url'], 'headers': f.get('headers') or {}, 'ext': f.get('ext') or 'mp4', 'size': f.get('filesize')}
    if k == 'segments':
        base = f.get('fragment_base_url') or ''
        d['segments'] = [fr.get('url') or (base + fr.get('path', '')) for fr in f.get('fragments') or []]
    return d


def plan(info, want):
    fmts = [f for f in info.get('formats') or [] if proto_kind(f)]
    audio = sorted([f for f in fmts if has_audio(f) and not has_video(f)],
                   key=lambda f: ((f.get('ext') == 'm4a'), f.get('abr') or f.get('tbr') or 0), reverse=True)
    if want == 'audio':
        if audio:
            a = audio[0]
            return [part(a)], False, a.get('ext') or 'm4a'
        muxed = [f for f in fmts if has_audio(f)]
        return ([part(muxed[-1])], False, 'mp4') if muxed else None
    heights = sorted({f.get('height') or 0 for f in fmts if has_video(f)})
    cap = next((h for h in heights if h >= 360), heights[-1] if heights else 0)
    small = lambda f: (f.get('height') or 0) <= max(cap, 720)
    muxed = sorted([f for f in fmts if has_video(f) and has_audio(f) and small(f)], key=lambda f: (f.get('height') or 0, f.get('tbr') or 0))
    vonly = sorted([f for f in fmts if has_video(f) and not has_audio(f) and small(f) and f.get('ext') == 'mp4' and proto_kind(f) != 'hls'],
                   key=lambda f: (f.get('height') or 0, (f.get('vcodec') or '').startswith('avc'), f.get('tbr') or 0))
    m4a = [a for a in audio if a.get('ext') == 'm4a' and proto_kind(a) != 'hls']
    if vonly and m4a and (not muxed or (vonly[-1].get('height') or 0) > (muxed[-1].get('height') or 0)):
        return [part(vonly[-1]), part(m4a[0])], True, 'mp4'
    if muxed:
        f = muxed[-1]
        return [part(f)], False, 'mp4' if proto_kind(f) == 'hls' else (f.get('ext') or 'mp4')
    # Picture and sound as two streams: the engine puts them into MP4 and joins them.
    streams = [f for f in fmts if has_video(f) and small(f) and proto_kind(f) == 'hls']
    sounds = [f for f in fmts if has_audio(f) and not has_video(f) and proto_kind(f) == 'hls']
    if streams and sounds:
        return [part(max(streams, key=lambda f: f.get('height') or 0)), part(sounds[-1])], True, 'mp4'
    return None


def ffprobe(path):
    r = subprocess.run(['ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', path], capture_output=True, text=True)
    if r.returncode:
        return None
    return json.loads(r.stdout)


def main():
    os.makedirs(OUT, exist_ok=True)
    svc = yfme_service.Service(os.path.join(OUT, '.data'))
    yfme_service._local.bridge = CliBridge()
    rows = []
    for i, (name, url, want) in enumerate(SITES):
        t0 = time.time()
        status, detail = 'fail', ''
        try:
            info = svc.probe(url)
            if info['kind'] == 'several':
                info = next(i for i in info['items'] if i.get('formats'))
            p = plan(info, want)
            if not p:
                status, detail = 'no plan', f"{len(info.get('formats') or [])} formats"
            else:
                parts, mux, ext = p
                spec = {'id': f'e2e{i}', 'dir': OUT, 'stem': name, 'ext': ext, 'parts': parts, 'mux': mux}
                spec_path = os.path.join(OUT, f'spec{i}.json')
                with open(spec_path, 'w') as fh:
                    json.dump(spec, fh)
                r = subprocess.run([FETCH, spec_path], capture_output=True, text=True, timeout=900)
                if r.returncode:
                    status, detail = 'download failed', r.stderr.strip().splitlines()[-1][:160]
                else:
                    path = r.stdout.strip()
                    probe = ffprobe(path)
                    kinds = sorted({s['codec_type'] for s in (probe or {}).get('streams', [])})
                    dur = float((probe or {}).get('format', {}).get('duration') or 0)
                    ok = probe and ('video' in kinds if want == 'video' else 'audio' in kinds) and dur > 0
                    status = 'ok' if ok else 'bad file'
                    detail = f"{'+'.join(kinds)} {dur:.0f}s {os.path.getsize(path)/1e6:.1f} MB {'merged' if mux else ''}".strip()
        except Exception as e:  # noqa: BLE001
            err = yfme_service.classify_error(e)
            status, detail = err['code'], err['message'][:160]
        rows.append((name, status, detail, time.time() - t0))
        print(f'{name:16} {status:16} {detail}  ({rows[-1][3]:.1f}s)', flush=True)

    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if summary:
        with open(summary, 'a') as fh:
            fh.write('| Site | Result | Detail | Time |\n|---|---|---|---|\n')
            for n, s, d, t in rows:
                fh.write(f'| {n} | {s} | {d} | {t:.1f}s |\n')
    # Sites that block datacenter IPs (YouTube's bot check, logins) can't be the bar
    # here; these must work: a stream, an audio site, a clip, a direct file.
    # (Joining video + audio is checked separately by tool/join_check.sh.)
    core = [r for r in rows if r[0] in ('TED (HLS)', 'SoundCloud', 'Twitch clip', 'Direct file')]
    sys.exit(0 if all(r[1] == 'ok' for r in core) else 1)


if __name__ == '__main__':
    main()
