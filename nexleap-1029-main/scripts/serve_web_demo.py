"""Loopback-only demo server with bounded MP4 Range support. No upload endpoint."""
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import unquote, urlsplit
import argparse, re
ROOT=Path(__file__).resolve().parents[1]
ALLOWED=[ROOT/'WebDemo',ROOT/'DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle']
class Handler(SimpleHTTPRequestHandler):
    def translate_path(self,path):
        candidate=(ROOT/unquote(urlsplit(path).path).lstrip('/')).resolve()
        if not any(candidate==p or p in candidate.parents for p in ALLOWED):return str(ROOT/'WebDemo/__not_found__')
        return str(candidate)
    def send_head(self):
        self.remaining=None
        p=Path(self.translate_path(self.path))
        if p.is_dir():p=p/'index.html'
        if not p.is_file():self.send_error(404);return None
        size=p.stat().st_size;start=0;end=size-1;header=self.headers.get('Range')
        if header:
            m=re.fullmatch(r'bytes=(\d*)-(\d*)',header)
            if not m or not any(m.groups()):self.send_error(416);return None
            if not m[1]:start=max(0,size-int(m[2]))
            else:start=int(m[1]);end=min(end,int(m[2])) if m[2] else end
            if start>=size or end<start:self.send_response(416);self.send_header('Content-Range',f'bytes */{size}');self.end_headers();return None
        f=p.open('rb');f.seek(start);self.remaining=end-start+1
        self.send_response(206 if header else 200)
        self.send_header('Content-Type',self.guess_type(str(p)))
        self.send_header('Accept-Ranges','bytes');self.send_header('Content-Length',str(self.remaining))
        self.send_header('Cache-Control','no-cache')
        self.send_header('X-Content-Type-Options','nosniff')
        if header:self.send_header('Content-Range',f'bytes {start}-{end}/{size}')
        self.end_headers();return f
    def copyfile(self,source,outputfile):
        try:
            while self.remaining and self.remaining>0:
                chunk=source.read(min(self.remaining,65536))
                if not chunk:break
                outputfile.write(chunk);self.remaining-=len(chunk)
        except (BrokenPipeError,ConnectionResetError):pass
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--port',type=int,default=8280);args=parser.parse_args()
    print(f'http://127.0.0.1:{args.port}/WebDemo/index.html',flush=True)
    ThreadingHTTPServer(('127.0.0.1',args.port),Handler).serve_forever()
