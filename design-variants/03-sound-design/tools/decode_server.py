"""Tiny local server: serves this folder and saves POSTed files into out/.

The page decode.html decodes the mp3s with Web Audio in the browser and posts
back 32-bit float mono PCM, which process.py then trims and writes as WAV.
"""
import http.server
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
os.makedirs(os.path.join(ROOT, 'out'), exist_ok=True)


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def do_POST(self):
        name = os.path.basename(self.path)
        size = int(self.headers['Content-Length'])
        data = self.rfile.read(size)
        with open(os.path.join(ROOT, 'out', name), 'wb') as f:
            f.write(data)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'ok')


http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), Handler).serve_forever()
