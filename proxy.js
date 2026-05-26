#!/usr/bin/env node
const http = require('http');
const { spawn } = require('child_process');
const { URL } = require('url');

const PORT = process.env.PORT || 9378;
const OPENCODE_URL = process.env.OPENCODE_URL || 'http://127.0.0.1:9379';
const SERVER_PASSWORD = process.env.OPENCODE_SERVER_PASSWORD || '';
const OPENCODE_USERNAME = process.env.OPENCODE_SERVER_USERNAME || 'opencode';

function checkAuth(req, res) {
    if (!SERVER_PASSWORD) return true;
    const auth = req.headers['authorization'] || '';
    const expected = 'Basic ' + Buffer.from(OPENCODE_USERNAME + ':' + SERVER_PASSWORD).toString('base64');
    if (auth !== expected) {
        res.writeHead(401, { 'WWW-Authenticate': 'Basic realm="Phone Code"' });
        res.end('Unauthorized');
        return false;
    }
    return true;
}

function serveHtml(res) {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(`<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<title>Phone Code</title>
<style>
* { box-sizing: border-box; margin: 0; padding: 0; }
body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #1a1a2e; color: #e0e0e0; height: 100dvh; display: flex; flex-direction: column; }
#output { flex: 1; overflow-y: auto; padding: 12px; white-space: pre-wrap; font-size: 14px; }
#output .user { color: #7ec8e3; }
#output .assistant { color: #c0c0c0; }
#output .tool { color: #a0a0a0; font-style: italic; }
#output .error { color: #ff6b6b; }
#input-area { display: flex; padding: 8px; border-top: 1px solid #333; background: #16213e; }
#input-area input { flex: 1; padding: 12px; font-size: 16px; border: 1px solid #444; border-radius: 8px; background: #0f3460; color: #fff; outline: none; }
#input-area button { margin-left: 8px; padding: 12px 16px; font-size: 16px; border: none; border-radius: 8px; background: #e94560; color: #fff; cursor: pointer; }
#status { text-align: center; padding: 4px; font-size: 12px; color: #666; }
</style>
</head>
<body>
<div id="output"></div>
<div id="status">Ready</div>
<div id="input-area">
  <input type="text" id="msg" placeholder="Ask opencode..." autofocus autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false">
  <button onclick="send()">Send</button>
</div>
<script>
const output = document.getElementById('output');
const status = document.getElementById('status');
const input = document.getElementById('msg');
input.addEventListener('keydown', e => { if (e.key === 'Enter') send(); });

async function send() {
    const msg = input.value.trim();
    if (!msg) return;
    input.value = '';
    output.innerHTML += '<div class="user">> ' + msg + '</div>';
    status.textContent = 'Thinking...';
    try {
        const res = await fetch('/chat', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ message: msg }) });
        const reader = res.body.getReader();
        const decoder = new TextDecoder();
        let buf = '';
        while (true) {
            const { done, value } = await reader.read();
            if (done) break;
            buf += decoder.decode(value, { stream: true });
            const lines = buf.split('\\n');
            buf = lines.pop();
            for (const line of lines) {
                if (!line) continue;
                try {
                    const evt = JSON.parse(line);
                    if (evt.type === 'assistant' && evt.message) {
                        output.innerHTML += '<div class="assistant">' + evt.message + '</div>';
                    } else if (evt.type === 'tool_use') {
                        output.innerHTML += '<div class="tool">[tool] ' + (evt.tool || '') + '</div>';
                    } else if (evt.error) {
                        output.innerHTML += '<div class="error">' + evt.error + '</div>';
                    }
                } catch {}
            }
        }
        output.scrollTop = output.scrollHeight;
    } catch (e) {
        output.innerHTML += '<div class="error">Connection error: ' + e.message + '</div>';
    }
    status.textContent = 'Ready';
}
</script>
</body>
</html>`);
}

function handleChat(req, res) {
    let body = '';
    req.on('data', c => body += c);
    req.on('end', () => {
        let message = '';
        try { message = JSON.parse(body).message || ''; } catch {}
        if (!message) { res.writeHead(400); res.end('missing message'); return; }

        res.writeHead(200, {
            'Content-Type': 'text/plain; charset=utf-8',
            'Transfer-Encoding': 'chunked',
            'Cache-Control': 'no-cache',
            'X-Content-Type-Options': 'nosniff',
        });

        const proc = spawn('/usr/local/bin/opencode', [
            'run', '--attach', OPENCODE_URL, '--format', 'json', '--continue', '--thinking', message
        ], { env: { ...process.env, HOME: process.env.HOME || '/home/phonecoder' } });

        proc.stdout.on('data', d => res.write(d));
        proc.stderr.on('data', d => res.write(JSON.stringify({ error: d.toString().trim() }) + '\n'));
        proc.on('close', () => res.end());
    });
}

http.createServer((req, res) => {
    if (!checkAuth(req, res)) return;
    const url = new URL(req.url, 'http://localhost');
    if (req.method === 'GET' && url.pathname === '/') return serveHtml(res);
    if (req.method === 'POST' && url.pathname === '/chat') return handleChat(req, res);
    res.writeHead(404); res.end();
}).listen(PORT, '0.0.0.0', () => console.log('phone-code proxy listening on port', PORT));
