#!/usr/bin/env python3
"""Fails when a library in an APK needs one that is neither in it nor part of Android: such an app does not start, and nothing else
says so. Usage: apk_libs.py <apk>..."""
import collections, os, re, subprocess, sys, tempfile, zipfile

# What Android gives every app: https://developer.android.com/ndk/guides/stable_apis
ANDROID = set(
    "libc libm libdl liblog libandroid libz libEGL libGLESv1_CM libGLESv2 libGLESv3 libOpenSLES libaaudio libamidi libcamera2ndk "
    "libjnigraphics libmediandk libnativewindow libneuralnetworks libvulkan libbinder_ndk libicu libicuuc libicui18n libstdc++".split()
)


def needs(path):
    out = subprocess.run(["readelf", "-dW", path], check=True, capture_output=True, text=True).stdout
    return re.findall(r"\(NEEDED\).*\[(.+)\]", out)


bad = False
for apk in sys.argv[1:]:
    with zipfile.ZipFile(apk) as z, tempfile.TemporaryDirectory() as tmp:
        by_kind = collections.defaultdict(list)
        for n in z.namelist():
            m = re.fullmatch(r"lib/([^/]+)/([^/]+\.so)", n)
            if m:
                by_kind[m[1]].append(m[2])
        if not by_kind:
            sys.exit(f"{apk}: no libraries in it")
        for kind, libs in sorted(by_kind.items()):
            if "libyfme_bridge.so" not in libs:
                print(f"{apk}: {kind} has no core")
                bad = True
            for lib in libs:
                for need in needs(z.extract(f"lib/{kind}/{lib}", tmp)):
                    if need not in libs and need.removesuffix(".so") not in ANDROID:
                        print(f"{apk}: {kind}/{lib} needs {need}, which is not there")
                        bad = True
            print(f"{apk}: {kind}, {len(libs)} libraries looked at")
sys.exit(bad)
