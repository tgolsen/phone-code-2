#!/bin/bash
# Onboarding test: fresh device to coding session in under 10 minutes (Validation #1)

set -u

PASSED=0
FAILED=0
pass() { echo "  PASS $1"; PASSED=$((PASSED + 1)); }
fail() { echo "  FAIL $1: $2"; FAILED=$((FAILED + 1)); }

echo "Onboarding Test (Validation #1: fresh device < 10 min)"
echo "====================================================="

if ! command -v python3 >/dev/null 2>&1; then
    echo "  SKIP: python3 required for mock session broker"
    exit 0
fi

TMP=$(mktemp -d)
cleanup() {
    [ -n "${MOCK_PID:-}" ] && kill "$MOCK_PID" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$TMP"
}
trap cleanup EXIT

FAKE_HOME="$TMP/home"
mkdir -p "$FAKE_HOME"
BIN="$TMP/bin"
mkdir -p "$BIN"

cat > "$BIN/ssh" <<'EOF'
#!/bin/bash
echo "$@" >> "${SSH_LOG:?}"
echo "mock-password"
exit 0
EOF

cat > "$BIN/timeout" <<'EOF'
#!/bin/bash
shift
exec "$@"
EOF

for cmd in open termux-open-url termux-clipboard-set; do
    printf '#!/bin/bash\nexit 0\n' > "$BIN/$cmd"
done
chmod +x "$BIN"/*

cat > "$TMP/mock_broker.py" <<'PYEOF'
import json
import socketserver
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT_FILE, LOG_FILE, EXPECTED_KEY = sys.argv[1], sys.argv[2], sys.argv[3]
task = {"status": "PROVISIONING", "host": "pending", "polls": 0}

class Handler(BaseHTTPRequestHandler):
    def log(self, record):
        with open(LOG_FILE, "a") as f:
            f.write(record + "\n")

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = json.loads(self.rfile.read(length) or b"{}")
        key = self.headers.get("X-API-Key", "")
        self.log("POST project=%s pubkey_ok=%s key_ok=%s" % (
            body.get("project", ""),
            body.get("pubkey", "").startswith("ssh-ed25519"),
            key == EXPECTED_KEY,
        ))
        self.send_response(202)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({
            "task_arn": "mock-task-123",
            "host": "",
            "status": "PROVISIONING",
        }).encode())

    def do_GET(self):
        qs = parse_qs(urlparse(self.path).query)
        self.log("GET taskId=%s" % qs.get("taskId", ["?"])[0])
        task["polls"] += 1
        if task["polls"] >= 2:
            task["status"] = "RUNNING"
            task["host"] = "127.0.0.1"
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(task).encode())

    def do_DELETE(self):
        self.log("DELETE")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({"status": "STOPPED"}).encode())

    def log_message(self, *args):
        pass

class Dummy(socketserver.BaseRequestHandler):
    def handle(self):
        pass

threading.Thread(
    target=lambda: socketserver.TCPServer(("127.0.0.1", 2222), Dummy).serve_forever(),
    daemon=True,
).start()

httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(PORT_FILE, "w") as f:
    f.write(str(httpd.server_address[1]))
httpd.serve_forever()
PYEOF

python3 "$TMP/mock_broker.py" "$TMP/port" "$TMP/api.log" "test-api-key" &
MOCK_PID=$!
for _ in $(seq 1 50); do
    [ -s "$TMP/port" ] && break
    sleep 0.1
done
PORT=$(cat "$TMP/port")

CONFIG="$FAKE_HOME/.phone-code-config"
{
    grep -vE 'PHONE_CODE_API_URL|PHONE_CODE_API_KEY|GITHUB_USER|GITHUB_TOKEN' config.example
    printf 'export PHONE_CODE_API_URL="http://127.0.0.1:%s"\n' "$PORT"
    printf 'export PHONE_CODE_API_KEY="test-api-key"\n'
    printf 'export GITHUB_USER="testuser"\n'
    printf 'export GITHUB_TOKEN="test-token"\n'
} > "$CONFIG"

START=$(date +%s)
env HOME="$FAKE_HOME" \
    PHONE_CODE_CONFIG="$CONFIG" \
    SSH_LOG="$TMP/ssh.log" \
    PATH="$BIN:$PATH" \
    bash ./phone-code test-project > "$TMP/run.log" 2>&1
RC=$?
ELAPSED=$(( $(date +%s) - START ))

[ "$RC" -eq 0 ] && pass "phone-code exits 0" || fail "phone-code exits 0" "exit $RC"
[ "$ELAPSED" -lt 600 ] && pass "onboarding < 10 min (took ${ELAPSED}s)" || fail "onboarding < 10 min" "took ${ELAPSED}s"
grep -q 'POST project=test-project pubkey_ok=True key_ok=True' "$TMP/api.log" \
    && pass "session request sent with project, pubkey, API key" \
    || fail "session request sent with project, pubkey, API key" "missing or malformed"
grep -q 'GET taskId=mock-task-123' "$TMP/api.log" \
    && pass "session status polling occurred" \
    || fail "session status polling occurred" "no polling in api.log"
[ -s "$TMP/ssh.log" ] && pass "SSH connection attempted" || fail "SSH connection attempted" "ssh never invoked"
[ "$(cat "$FAKE_HOME/.phone-code/task" 2>/dev/null)" = "mock-task-123" ] \
    && pass "session state saved for reconnect" \
    || fail "session state saved for reconnect" "task file missing or wrong"
[ -f "$FAKE_HOME/.phone-code/key" ] && pass "SSH key stored" || fail "SSH key stored" "key file missing"
STATE_MODE=$(stat -f '%Lp' "$FAKE_HOME/.phone-code" 2>/dev/null || stat -c '%a' "$FAKE_HOME/.phone-code")
[ "$STATE_MODE" = "700" ] && pass "state dir mode 700" || fail "state dir mode 700" "got $STATE_MODE"
grep -q 'Reconnect' "$TMP/run.log" && pass "reconnect hint shown" || fail "reconnect hint shown" "not in output"

echo ""
echo "Results: $PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ] && echo "All onboarding tests passed." || exit 1
