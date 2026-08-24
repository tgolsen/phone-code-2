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

## Design Decision (recorded 2026-08-24)

**Approach A — Always-on Fargate + tmux.** The open persistence question is closed:

- The Fargate task lives for days or until the user runs `--stop`. The 15-minute idle auto-stop is removed; the watchdog keeps saving but never kills the task.
- The opencode TUI runs inside a tmux session. Reconnect = `tmux attach`; a second device attaches with `tmux attach -d`.
- `opencode serve` + web proxy keep running in the background regardless of SSH connections — the agent keeps working while the phone is disconnected.
- Workspace safety = existing 5-minute git auto-push to the session branch.
- Cost control = Fargate SPOT capacity provider + task size ≤ 0.5 vCPU / 1 GB (~$5–15/mo).
- `--stop` performs a final save/push, then DELETE via the broker, then cleans local state.

The office2 framework drives implementation of this decision via
`epics/phone-code/` (epic.json + validations.js + context.md in the office2 repo).
Run it with `node src/execute-prime-directive.js --epic=phone-code`.

## Validation

Success is defined by two layers:

1. **Executable suite** — `epics/phone-code/validations.js` in the office2 repo: 19
   deterministic checks (static + local test runs) that the orchestration loop
   drives. Run standalone: `node epics/phone-code/validations.js`.
2. **Human acceptance** — `docs/validations.md` in this repo: the live-phone checks
   (airplane mode, 8-hour idle, real dictation) that a machine can't perform.

If a validation doesn't pass, the epic goal it belongs to isn't done.
