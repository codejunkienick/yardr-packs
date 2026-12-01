# A stand-in for Google's Play Developer API (androidpublisher v3), for the calls
# the test makes through the real yardr. It answers every request with the body
# and status the test has left in its answer files, read again for each request,
# so one process serves every case in turn. It records each request in the log it
# is given: the method, and the path and query exactly as they arrived, whether
# Authorization held "Bearer <the token the test's mint printed>" (ok, WRONG for
# another value, missing for none), the Accept, Content-Type and User-Agent
# headers, and the body: a JSON body with its keys in order, any other body as
# the number of bytes it held and their sha256, never the bytes. Any method is
# recorded, so that a request that is not the one expected shows in a golden.
#
# One thing it answers on its own: a bundle. Google's upload answers the version
# code and the sha1 and sha256 of the bytes it was sent, so the stand-in answers
# the answer file's body with the digests of what it received put in. A request to
# the upload path whose body is not the bytes of a file (no body, JSON) is answered
# 400, as the service refuses one that is no bundle. The test holds the answered
# sha256 to the local file's: that is what shows the whole bundle arrived, as it
# stands.
#
# The token is not in the log: it is read from the token file, where the test
# wrote it, and compared there. It writes the port it bound, on 127.0.0.1, to the
# file it is given once it listens.
#
#   python3 -I standin.py <port file> <request log> <answer file> <token file>
#
# The status is the first line of <answer file>.status, 200 if there is no such
# file.
import hashlib
import http.server
import json
import os
import sys

port_file, log_file, answer_file, token_file = sys.argv[1:5]
with open(token_file) as f:
    token = f.readline().strip()

UPLOAD_PREFIX = "/upload/androidpublisher/v3/applications/"


def auth(header):
    """Returns "ok", "WRONG" or "missing": the token goes as a Bearer."""
    if not header:
        return "missing"
    return "ok" if header == "Bearer " + token else "WRONG"


def is_upload(command, path):
    return command == "POST" and path.startswith(UPLOAD_PREFIX) and path.split("?")[0].endswith("/bundles")


class Handler(http.server.BaseHTTPRequestHandler):
    def handle_any(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        lines = ["%s %s" % (self.command, self.path), "  auth: %s" % auth(self.headers.get("Authorization"))]
        for name in ("Accept", "Content-Type", "User-Agent"):
            value = self.headers.get(name)
            if value is not None:
                lines.append("  %s: %s" % (name.lower(), value))
        if raw:
            try:
                lines.append("  body: " + json.dumps(json.loads(raw), separators=(",", ":")))
            except ValueError:
                lines.append("  body: raw size=%d sha256=%s" % (len(raw), hashlib.sha256(raw).hexdigest()))
        with open(log_file, "a") as f:
            f.write("\n".join(lines) + "\n")
        status = 200
        if os.path.exists(answer_file + ".status"):
            with open(answer_file + ".status") as f:
                status = int(f.readline())
        with open(answer_file, "rb") as f:
            body = f.read()
        if is_upload(self.command, self.path) and status == 200:
            if not raw or self.headers.get("Content-Type") != "application/octet-stream":
                status = 400
                body = json.dumps({"error": {"code": 400, "message": "Invalid bundle: no bytes were sent as application/octet-stream.", "status": "INVALID_ARGUMENT"}}).encode()
            else:
                answer = json.loads(body)
                answer["sha1"] = hashlib.sha1(raw).hexdigest()
                answer["sha256"] = hashlib.sha256(raw).hexdigest()
                body = json.dumps(answer).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=UTF-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = handle_any

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
