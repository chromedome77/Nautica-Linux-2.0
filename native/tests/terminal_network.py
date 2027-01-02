"""Run on the disposable test desktop after opening Terminal. No Internet traffic."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import sys
import threading
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps.terminal_service import account_env

class Request(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"Pacific loopback")

env = account_env(Path.home())
with HTTPServer(("127.0.0.1",0),Request) as server:
    server.timeout=6
    worker=threading.Thread(target=server.handle_request,daemon=True)
    worker.start()
    actual=subprocess.check_output(["curl","-q","-fsS","--max-time","4","-4",
                                    f"http://localhost:{server.server_port}/"],env=env)
    worker.join(7)
    assert actual==b"Pacific loopback"
    print("Private curl, localhost lookup and TCP passed.")
