"""yfme extractor service.

Runs inside the app (embedded Python) and answers link questions for the UI
over a local socket, one JSON object per line. yt-dlp does the extraction;
the app's Rust engine does the downloading and solves YouTube's JS checks.
"""
from __future__ import annotations

import json
import os
import socket
import sys
import threading
import traceback

# The embedded runtime runs this file without __file__; the app directory is
# already first on sys.path there.
try:
    HERE = os.path.dirname(os.path.abspath(__file__))
except NameError:
    HERE = None
if HERE and HERE not in sys.path:
    sys.path.insert(0, HERE)

import yfme_service  # noqa: E402


def main() -> None:
    port_file = os.environ.get('YFME_PORT_FILE') or os.path.join(os.getcwd(), 'yfme.port')
    token = os.environ.get('YFME_TOKEN', '')
    data_dir = os.environ.get('YFME_DATA_DIR') or os.getcwd()
    service = yfme_service.Service(data_dir=data_dir, newer=os.environ.get('YFME_YTDLP'))

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(('127.0.0.1', 0))
    srv.listen(4)
    port = srv.getsockname()[1]
    tmp = port_file + '.tmp'
    with open(tmp, 'w') as f:
        f.write(str(port))
    os.replace(tmp, port_file)

    while True:
        conn, _ = srv.accept()
        threading.Thread(target=yfme_service.serve_connection,
                         args=(conn, token, service), daemon=True).start()


try:
    main()
except Exception:  # pragma: no cover - last-resort log for the app
    traceback.print_exc()
    raise
