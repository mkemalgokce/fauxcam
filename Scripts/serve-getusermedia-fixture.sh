#!/usr/bin/env bash
# Serves Fixture/GetUserMedia over HTTPS so Safari exposes navigator.mediaDevices
# (HTTP to a LAN IP is not a secure context — mediaDevices is undefined).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FIXTURE="$ROOT/Fixture/GetUserMedia"
CERT_DIR="${FAUXCAM_HTTPS_CERT_DIR:-/tmp/fauxcam-https}"
PORT="${FAUXCAM_FIXTURE_PORT:-8765}"
HOST_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo 127.0.0.1)"

mkdir -p "$CERT_DIR"
if [[ ! -f "$CERT_DIR/cert.pem" || ! -f "$CERT_DIR/key.pem" ]]; then
  openssl req -x509 -newkey rsa:2048 \
    -keyout "$CERT_DIR/key.pem" -out "$CERT_DIR/cert.pem" \
    -days 365 -nodes \
    -subj "/CN=${HOST_IP}" \
    -addext "subjectAltName=IP:${HOST_IP},DNS:localhost" >/dev/null 2>&1
fi

UDID="$(xcrun simctl list devices booted | awk -F'[()]' '/Booted/{print $2; exit}')"
if [[ -n "${UDID:-}" ]]; then
  xcrun simctl keychain "$UDID" add-root-cert "$CERT_DIR/cert.pem" >/dev/null 2>&1 || true
fi

echo "Serving $FIXTURE on https://${HOST_IP}:${PORT}/"
echo "Trust the cert in Simulator if Safari shows a warning, then open the URL above."
cd "$FIXTURE"
exec python3 - "$CERT_DIR" "$PORT" <<'PY'
import http.server, ssl, socketserver, sys, os
cert_dir, port = sys.argv[1], int(sys.argv[2])
class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()
class ReuseTCPServer(socketserver.TCPServer):
    allow_reuse_address = True
httpd = ReuseTCPServer(("0.0.0.0", port), Handler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(certfile=os.path.join(cert_dir, "cert.pem"), keyfile=os.path.join(cert_dir, "key.pem"))
httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
httpd.serve_forever()
PY
