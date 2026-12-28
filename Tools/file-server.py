"""A slow local file server that can continue a download, like the real one."""
import sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
data = open(sys.argv[1], 'rb').read()
class H(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def do_GET(self):
        r = self.headers.get('Range'); start = int(r.split('=')[1].split('-')[0]) if r else 0
        self.send_response(206 if r else 200)
        if r: self.send_header('Content-Range', f'bytes {start}-{len(data)-1}/{len(data)}')
        for k, v in (('Content-Length', len(data) - start), ('Accept-Ranges', 'bytes'), ('ETag', '"one"'), ('Last-Modified', 'Mon, 28 Dec 2026 10:00:00 GMT'), ('Content-Type', 'application/octet-stream')): self.send_header(k, str(v))
        self.end_headers()
        try:
            for i in range(start, len(data), 1 << 20): self.wfile.write(data[i:i + (1 << 20)]); time.sleep(0.25)
        except OSError: pass
ThreadingHTTPServer(('127.0.0.1', 8766), H).serve_forever()
