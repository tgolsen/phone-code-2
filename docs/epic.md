# Epic: Phone Code — A Remote Dev Machine for Your Phone

## Vision

Code from your phone with the same experience as running opencode locally — except the machine is remote, survives disconnects, and keeps working when you put the phone down. The phone is a thin SSH terminal client; the work lives on a long-running remote instance.

**Why it matters:** Today the tool isn't worth using — the setup/config friction outweighs the value. The epic flips that ratio: one command from any phone, and you're back in your work, exactly where you left off.

## Goals

1. **Persistent instance** — lives for days or until you stop it, within ~$5–15/mo
2. **Reconnect, don't restart** — a dropped SSH connection never kills your session; reconnecting resumes the exact conversation and terminal state
3. **Agent keeps working** — the opencode agent continues tasks while you're disconnected; you check in later
4. **Reliable on bad networks** — bus/train WiFi: no data loss, no orphaned state, safe auto-save
5. **Minimal setup friction** — one-time onboarding in minutes; config in one place; works on Termux/iSH/a-Shell with only ssh/curl
6. **Phone ergonomics** — OS dictation (not custom voice), minimal typing

## Non-Goals

- Not a product for others (personal tool)
- Web UI is not primary (SSH terminal is)
- No custom voice integration
- No multi-user collaboration

## Current State (Baseline)

- MVP works end-to-end: Fargate + Lambda session broker + SSH + opencode
- Ephemeral by design: 15-min idle auto-stop, 5-min auto-push, timestamped branches
- The gap: sessions are short-lived, terminal dies on disconnect, setup friction high

## Open Design Question

The current Fargate model is ephemeral. Persistence likely needs a different compute/attach mechanism (e.g., tmux-style session persistence, different instance type, or different AWS service). This gets resolved in design docs, not in this epic.

## Validation

Success is defined by `docs/validations.md` — 19 concrete checks. If a validation doesn't pass, the epic goal it belongs to isn't done.
