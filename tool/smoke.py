#!/usr/bin/env python3
"""Starts a built yfme and uses it once: its window opens, a text goes in through the command line and is found again.

    tool/smoke.py <the app> <the yfme program beside it> [--picture shot.png] [--seconds 120] [--film <a link>]

It has a chat of its own in a folder of its own, and ends the yfme it started. Only with `--film` does it go out: then a public video has to be
saved, which needs the Python and the ffmpeg inside the package.
"""

import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

TEXT = "The smoke test dropped this, violet-otter-42"
WORDS = "violet otter"


class Failed(Exception):
    pass


def picture(path):
    """The screen as a PNG, where the system has a program for it. Gives whether there is one."""
    if sys.platform == "win32":
        script = (
            "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;"
            "$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;"
            "$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;"
            "[System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);"
            "$i.Save($env:YFME_PICTURE)"
        )
        command = ["powershell", "-NoProfile", "-Command", script]
    elif sys.platform == "darwin":
        command = ["screencapture", "-x", path]
    else:
        command = ["import", "-window", "root", path]
    if not shutil.which(command[0]):
        return False
    env = dict(os.environ, YFME_PICTURE=os.path.abspath(path))
    done = subprocess.run(command, env=env, capture_output=True, timeout=60)
    return done.returncode == 0 and os.path.exists(path)


def colours(path):
    """How many colours a picture has, or None when nothing here can count them."""
    if not shutil.which("identify"):
        return None
    done = subprocess.run(["identify", "-format", "%k", path], capture_output=True, text=True, timeout=60)
    return int(done.stdout) if done.returncode == 0 and done.stdout.strip().isdigit() else None


def crash(pid):
    """What a Mac wrote about a crash of this one: the reason, and where it was."""
    time.sleep(4)  # it writes a moment later
    for f in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/yfme*.ips")):
        with open(f, encoding="utf-8", errors="replace") as o:
            try:
                r = json.loads(o.read().split("\n", 1)[1])
            except (IndexError, ValueError):
                continue
        if r.get("pid") != pid:
            continue
        images = r.get("usedImages", [])
        frames = r.get("threads", [{}])[r.get("faultingThread", 0)].get("frames", [])[:70]
        where = [f"{images[x['imageIndex']].get('name', '?')} {x.get('symbol', x.get('imageOffset'))}" for x in frames]
        return "\n".join([str(r.get("exception")), str(r.get("termination")), str(r.get("asi")), *where])
    return "no report of a crash"


def small_on_windows(pid):
    """How many colours the smallest visible window of yfme has on the screen. None where there is only yfme's own."""
    import ctypes
    from ctypes import wintypes

    user = ctypes.windll.user32
    # Without it the places of windows are not those of the picture on a screen with large letters.
    user.SetProcessDPIAware()
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def each(window, _):
        of, r = wintypes.DWORD(), wintypes.RECT()
        user.GetWindowThreadProcessId(window, ctypes.byref(of))
        user.GetWindowRect(window, ctypes.byref(r))
        w, h = r.right - r.left, r.bottom - r.top
        if of.value == pid and user.IsWindowVisible(window) and w > 100 and h > 100:
            found.append((w * h, r.left, r.top, w, h))
        return True

    user.EnumWindows(each, 0)
    print("Its windows:", sorted(found))
    if len(found) < 2:
        return None
    _, x, y, w, h = min(found)
    script = (
        "Add-Type -AssemblyName System.Drawing;"
        f"$i=New-Object System.Drawing.Bitmap {w},{h};"
        f"[System.Drawing.Graphics]::FromImage($i).CopyFromScreen({x},{y},0,0,$i.Size);"
        "$c=@{};"
        f"for($x=0;$x -lt {w};$x+=3){{for($y=0;$y -lt {h};$y+=3){{$c[$i.GetPixel($x,$y).ToArgb()]=1}}}};"
        "$c.Count"
    )
    done = subprocess.run(["powershell", "-NoProfile", "-Command", script], capture_output=True, text=True, timeout=60)
    return int(done.stdout.strip() or 0)


def save(film, ask, alive):
    if (r := ask("send", film)).returncode != 0:
        raise Failed(f"The link did not go in: {r.stderr.strip()}")
    end = time.monotonic() + 240
    said = ""
    while time.monotonic() < end:
        time.sleep(2)
        alive()
        if (r := ask("list", "-n", "1")).returncode != 0:
            raise Failed(f"The chat does not answer: {r.stderr.strip()}")
        said = r.stdout
        things = json.loads(said)
        thing = (things if isinstance(things, list) else things.get("things") or [{}])[0]
        state = ((thing.get("f") or {}).get("save") or {}).get("state")
        if state == "failed":
            raise Failed(f"The video was not saved: {said.strip()}")
        if '"video/' in said and state in (None, "done"):
            return
    raise Failed(f"The video did not come: {said.strip()}")


def smoke(app, cli, seconds, shot, film):
    folder = tempfile.mkdtemp(prefix="yfme-smoke-")
    env = dict(os.environ, YFME_DIR=folder, YFME_OFFLINE="0" if film else "1", YFME_SMOKE_ASK=os.path.join(folder, "ask"))
    log = open(os.path.join(folder, "smoke.log"), "w+b")
    running = None

    def ask(*words):
        return subprocess.run(
            [cli, "--json", "--dir", folder, *words], env=env, capture_output=True, text=True, encoding="utf-8", timeout=60
        )

    def alive():
        if running.poll() is not None:
            raise Failed(f"yfme ended by itself with {running.returncode}")

    asking = os.path.join(folder, "ask")

    def inside(word, windows=("main",)):
        """Every window draws itself for us. Only a Mac needs it: there nobody else may look at the screen."""
        if sys.platform != "darwin" and not os.environ.get("SMOKE_INSIDE"):
            return
        with open(asking, "w") as f:
            f.write(word)
        for window in windows:
            said, end = f"{asking}.{word}.{window}", time.monotonic() + 40
            while not os.path.exists(said + ".txt"):
                alive()
                if time.monotonic() > end:
                    raise Failed(f"{window} does not answer to {word}")
                time.sleep(0.2)
            alive()
            with open(said + ".txt", encoding="utf-8") as f:
                n = f.read()
            print(f"{word}: {window} has {n} colours.")
            if shot and os.path.exists(said + ".png"):
                root, end_ = os.path.splitext(shot)
                shutil.copy(said + ".png", f"{root}-{word}-{window}{end_}")
            if not n.isdigit() or int(n) < 20:
                raise Failed(f"{window} stayed empty at {word}: {n}")

    try:
        running = subprocess.Popen([app], env=env, stdout=log, stderr=subprocess.STDOUT)
        end = time.monotonic() + seconds
        # The command line opens the chat itself when no yfme holds it, and would be in the way of one that is still starting.
        while not os.path.exists(os.path.join(folder, "log.db")):
            alive()
            if time.monotonic() > end:
                raise Failed(f"yfme did not open its chat in {seconds} seconds")
            time.sleep(0.2)
        # Only a yfme that runs answers `open`.
        while (r := ask("open", "chat")).returncode != 0:
            alive()
            if time.monotonic() > end:
                raise Failed(f"yfme did not open in {seconds} seconds: {r.stderr.strip() or r.stdout.strip()}")
            time.sleep(1)
        print("It starts and its window answers.")

        # A page needs a moment to be drawn. The picture is for a person to look at; one colour only means that nothing was drawn.
        time.sleep(5)
        alive()
        if shot and picture(shot):
            n = colours(shot)
            print(f"The screen is in {shot}" + (f", with {n} colours." if n is not None else "."))
            if n is not None and n < 50:
                raise Failed("The window stayed empty")

        if (r := ask("send", TEXT)).returncode != 0:
            raise Failed(f"The text did not go in: {r.stderr.strip()}")
        if (r := ask("find", WORDS)).returncode != 0 or TEXT not in r.stdout:
            raise Failed(f"The text was not found: {r.stderr.strip() or r.stdout.strip()}")
        print("A text goes in and is found.")
        inside("chat")
        inside("shake")
        json.loads(r.stdout)
        alive()

        # The small windows, first alone and then over yfme's own, which goes on drawing below them.
        for window in ("picker", "popup"):
            if (r := ask("open", window)).returncode != 0:
                raise Failed(f"The {window} did not open: {r.stderr.strip() or r.stdout.strip()}")
            time.sleep(4)
            alive()
            inside(window, (window, "main"))
            if shot:
                root, end_ = os.path.splitext(shot)
                picture(f"{root}-{window}{end_}")
            if sys.platform == "win32":
                n = small_on_windows(running.pid)
                print(f"The {window} has {n} colours.")
                if n is None or n < 20:
                    raise Failed(f"The {window} is not there or stayed empty")
            if (r := ask("send", f"{window} {TEXT}")).returncode != 0:
                raise Failed(f"With the {window} open nothing goes in: {r.stderr.strip()}")
            time.sleep(1)
            alive()
        inside("shake-again")
        print("The small windows open.")

        if film:
            save(film, ask, alive)
            print("A public video is saved.")

        running.terminate()
        try:
            running.wait(20)
        except subprocess.TimeoutExpired:
            running.kill()
            running.wait(20)
        running = None
        if (r := ask("find", WORDS)).returncode != 0 or TEXT not in r.stdout:
            raise Failed(f"After the end the text is gone: {r.stderr.strip() or r.stdout.strip()}")
        print("It ends, and the text is still there.")
    except (Failed, subprocess.TimeoutExpired, OSError, ValueError) as e:
        log.seek(0)
        print(log.read().decode("utf-8", "replace")[-8000:], file=sys.stderr)
        print(f"Smoke test: {e}", file=sys.stderr)
        if sys.platform == "darwin" and running and running.poll() is not None:
            print(crash(running.pid), file=sys.stderr)
        return 1
    finally:
        if running and running.poll() is None:
            running.kill()
            running.wait(20)
        log.close()
        shutil.rmtree(folder, ignore_errors=True)
    return 0


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("app")
    a.add_argument("cli")
    a.add_argument("--picture")
    a.add_argument("--seconds", type=int, default=120)
    a.add_argument("--film")
    o = a.parse_args()
    sys.exit(smoke(os.path.abspath(o.app), os.path.abspath(o.cli), o.seconds, o.picture, o.film))
