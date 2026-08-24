#!/bin/bash
set -e

PUBKEY="${PUBKEY:?PUBKEY required}"
PROJECT="${PROJECT:?PROJECT required}"
GITHUB_USER="${GITHUB_USER:?GITHUB_USER required}"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"
BRANCH_NAME="mobile-$(date +%Y%m%d-%H%M%S)"
REPO_URL="https://${GITHUB_USER}@github.com/${GITHUB_USER}/${PROJECT}.git"

echo "=== Phone Code Container ==="
echo "Project: $PROJECT"
echo "Branch:  $BRANCH_NAME"

# Write pubkey for SSH access
echo "$PUBKEY" > /home/phonecoder/.ssh/authorized_keys
chmod 600 /home/phonecoder/.ssh/authorized_keys
chown phonecoder:phonecoder /home/phonecoder/.ssh/authorized_keys

# Start sshd FIRST — keep it running no matter what
/usr/sbin/sshd
sleep 2
echo "SSHD running on port 2222"

# Clone or pull repo — NOT fatal if it fails
REPO_OK=0
cd /workspace
if [ -d "$PROJECT/.git" ]; then
    echo "Pulling existing repo..."
    git -C "$PROJECT" fetch origin 2>&1 || echo "  (fetch failed, continuing)"
    git -C "$PROJECT" checkout main 2>/dev/null || git -C "$PROJECT" checkout master 2>/dev/null || true
    git -C "$PROJECT" pull 2>&1 || echo "  (pull failed, continuing)"
    REPO_OK=1
else
    echo "Cloning repo..."
    if [ -n "$GITHUB_TOKEN" ]; then
        if git clone "https://${GITHUB_TOKEN}@github.com/${GITHUB_USER}/${PROJECT}.git" 2>&1; then
            REPO_OK=1
        else
            echo "  Clone failed. Check that the repo exists and your token has access."
            echo "  You can clone manually after connecting via SSH."
        fi
    else
        if git clone "$REPO_URL" 2>&1; then
            REPO_OK=1
        else
            echo "  Clone failed. Set GITHUB_TOKEN in your config or check repo name."
            echo "  You can clone manually after connecting via SSH."
        fi
    fi
fi

# Setup opencode (only if repo cloned successfully)
if [ "$REPO_OK" -eq 1 ]; then
    cd "/workspace/$PROJECT"
    chown -R phonecoder:phonecoder /workspace/"$PROJECT"

    # Create session branch
    git checkout -b "$BRANCH_NAME" 2>/dev/null || git checkout "$BRANCH_NAME" 2>/dev/null || true

    # Set up opencode API key (passed by Lambda via env var)
    if [ -n "${DEEPSEEK_API_KEY:-}" ]; then
        su - phonecoder -c "mkdir -p ~/.local/share/opencode && cat > ~/.local/share/opencode/auth.json" << AUTHJSON
{
    "deepseek": {
        "type": "api",
        "key": "${DEEPSEEK_API_KEY}"
    }
}
AUTHJSON
        chown phonecoder:phonecoder /home/phonecoder/.local/share/opencode/auth.json
        chmod 600 /home/phonecoder/.local/share/opencode/auth.json
    fi

    # Set up opencode profile for phonecoder
    su - phonecoder -c "
        mkdir -p ~/.opencode
        cat > ~/.opencode/config.json << 'EOFCFG'
{
    \"provider\": {
        \"deepseek\": {
            \"npm\": \"@ai-sdk/openai-compatible\",
            \"name\": \"DeepSeek\",
            \"options\": {
                \"baseURL\": \"https://api.deepseek.com/v1\"
            },
            \"models\": {
                \"deepseek-v4-pro\": {
                    \"name\": \"DeepSeek-V4-Pro\",
                    \"tools\": true
                },
                \"deepseek-chat\": {
                    \"name\": \"DeepSeek-V3.2\",
                    \"tools\": true
                },
                \"deepseek-reasoner\": {
                    \"name\": \"DeepSeek-R1\",
                    \"tools\": true
                }
            }
        }
    },
    \"model\": \"deepseek/deepseek-v4-pro\"
}
EOFCFG
    "

    # Generate password and start opencode headless server (backend only, on localhost)
    WEB_PASSWORD=$(openssl rand -hex 16 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d - || echo "phone-code-$(date +%s)")
    echo "$WEB_PASSWORD" > /home/phonecoder/.phone-password
    chown phonecoder:phonecoder /home/phonecoder/.phone-password
    chmod 600 /home/phonecoder/.phone-password
    echo "Starting opencode backend on 127.0.0.1:9379..."
    su - phonecoder -c "cd /workspace/$PROJECT && DEEPSEEK_API_KEY='$DEEPSEEK_API_KEY' /usr/local/bin/opencode serve --port 9379 --hostname 127.0.0.1 &" &
    echo "Starting web proxy on port 9378..."
    su - phonecoder -c "cd /workspace/$PROJECT && DEEPSEEK_API_KEY='$DEEPSEEK_API_KEY' OPENCODE_URL='http://127.0.0.1:9379' OPENCODE_SERVER_PASSWORD='$WEB_PASSWORD' PORT=9378 /usr/local/bin/node /usr/local/bin/phone-code-proxy.js &" &
    echo "  proxy starting on port 9378 (password: $WEB_PASSWORD)"

    # Start opencode TUI in a named tmux session so SSH disconnects never kill it.
    # TERM must be set: ECS containers have no TERM, and tmux refuses to start without one.
    su - phonecoder -c "TERM=xterm-256color tmux new-session -d -s opencode -c /workspace/$PROJECT 'opencode'" 2>/dev/null \
        || echo "  (tmux opencode session failed to start; login will create one)"

    # Launch watchdog in background (auto-push every 5 min; runs forever, never exits)
    cat > /home/phonecoder/watchdog.sh << 'WATCHDOG'
#!/bin/bash
PROJECT_DIR="$1"

save_and_push() {
    if git rev-parse --git-dir > /dev/null 2>&1; then
        if ! git diff --quiet || ! git diff --cached --quiet; then
            git add -A
            git commit -m "Auto-save: $(date)" || true
        fi
        CURRENT_BRANCH=$(git branch --show-current)
        if [ -n "$CURRENT_BRANCH" ] && [ "$CURRENT_BRANCH" != "main" ] && [ "$CURRENT_BRANCH" != "master" ]; then
            git push origin "$CURRENT_BRANCH" 2>/dev/null || git push -u origin "$CURRENT_BRANCH" 2>/dev/null
        fi
    fi
}

# One-shot: run save+push once and exit (used by phone-code --stop)
if [ "${1:-}" = "--save" ] || [ "${1:-}" = "save_and_push" ]; then
    save_and_push
    exit 0
fi

while true; do
    sleep 300
    save_and_push
done
WATCHDOG
    chmod +x /home/phonecoder/watchdog.sh

    # Start watchdog as root in the repo directory (git auth via env, no su needed)
    cd "/workspace/$PROJECT" && /home/phonecoder/watchdog.sh &
    WATCHDOG_PID=$!
fi

# Write motd with session info
if [ "$REPO_OK" -eq 1 ]; then
    cat > /etc/motd << MOTD
=== Phone Code Session ===
Project: $PROJECT
Branch:  $BRANCH_NAME
Repo:    /workspace/$PROJECT

Password: ${WEB_PASSWORD}
Auto-push every 5 min.
Task stays active until you run --stop.
MOTD
else
    cat > /etc/motd << MOTD
=== Phone Code Session ===
Project: $PROJECT

WARNING: Could not clone $PROJECT.
Check that the repo exists and your token has access.
The container is still running — you can clone manually.

Workspace: /workspace
MOTD
fi

# Create .bashrc that auto-launches opencode on login (if repo ok)
echo "$PROJECT" > /home/phonecoder/.phone-project

# .bash_profile: login shell → show MOTD → launch opencode
cat > /home/phonecoder/.bash_profile << 'PROFILE'
if [ -f ~/.bashrc ]; then
    . ~/.bashrc
fi
cat /etc/motd
PROJECT=$(cat /home/phonecoder/.phone-project 2>/dev/null || echo '')
PASSWORD=$(cat /home/phonecoder/.phone-password 2>/dev/null || echo '')
PUBLIC_IP=$(/usr/bin/curl -s --connect-timeout 3 http://169.254.170.2/v2/metadata 2>/dev/null | /usr/bin/sed -n 's/.*"PublicIPv4"[[:space:]]*":[[:space:]]*"\([^"]*\)".*/\1/p')
[ -z "$PUBLIC_IP" ] && PUBLIC_IP=$(/usr/bin/curl -s --connect-timeout 5 ifconfig.me 2>/dev/null)
if [ -n "$PROJECT" ] && [ -d "/workspace/$PROJECT" ]; then
    cd "/workspace/$PROJECT"
    if [ -n "$PUBLIC_IP" ] && [ -n "$PASSWORD" ]; then
        echo ""
        echo "  OpenCode Web: http://opencode:$PASSWORD@$PUBLIC_IP:9378"
        echo ""
    fi
    if command -v tmux >/dev/null 2>&1; then
        tmux attach-session -t opencode -d 2>/dev/null || tmux new-session -s opencode -c "/workspace/$PROJECT"
    fi
else
    cd /workspace
    echo ""
    echo "No project cloned. Clone one manually:"
    echo "  git clone https://github.com/your-org/your-repo.git"
fi
PROFILE

# .bashrc: all interactive shells — env setup only, no opencode launch
cat > /home/phonecoder/.bashrc << 'BASHRC'
if [ -f /etc/bashrc ]; then
    . /etc/bashrc
fi
export PS1='\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '
BASHRC
chown phonecoder:phonecoder /home/phonecoder/.bashrc /home/phonecoder/.bash_profile /home/phonecoder/.phone-project

echo "Container ready. Waiting for SSH connections..."

# Keep container alive (watchdog runs forever; task ends only via broker StopTask)
if [ -n "${WATCHDOG_PID:-}" ]; then
    wait "$WATCHDOG_PID" 2>/dev/null
else
    tail -f /var/log/auth.log 2>/dev/null || sleep infinity
fi
