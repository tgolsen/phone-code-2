# Validations

Each validation is a concrete check: do the thing, observe the result. A pass means its epic goal is satisfied.

**Verification tags:**
- `automated` — machine test, no human needed
- `semi` — partially automated; needs a live session, wall-clock time, or a real phone
- `manual` — human check by nature

**Framework mapping:** checks tagged `automated` below are enforced by the executable
suite at `epics/phone-code/validations.js` in the office2 repo (run:
`node epics/phone-code/validations.js`, loop: `node src/execute-prime-directive.js
--epic=phone-code`). Checks tagged `semi`/`manual` are human acceptance — the
framework asserts the code paths that make them possible, but only a live phone
proves them. Framework check IDs are listed per item.

## Setup friction (Goal 5)

1. **Fresh-device onboarding < 10 min** *(semi)* — factory-reset phone: install Termux + ssh + curl, copy one config file, run one command → inside opencode. The script-driven portion (config → keygen → API → SSH-ready) is machine-tested by `./test-onboarding.sh`; the Termux package install is a one-line manual step.
2. **Config is one file** *(automated)* — everything needed lives in a single config; no AWS credentials on the phone.
3. **No secrets on the phone** *(automated)* — the opencode API key and GitHub token live in AWS Secrets Manager; phone holds nothing sensitive.

## Session lifecycle (Goals 1, 2)

4. **Days-long idle survival** *(semi)* — session idle 8+ hours (overnight); instance still up; reconnect works. Policy check is automated (no short idle timers configured); the 8-hour observation is manual.
5. **Manual stop only** *(automated)* — instance stays up for days unless explicitly stopped; no auto-stop timer below that threshold.
6. **Airplane-mode toggle doesn't kill the session** *(semi)* — drop mid-task, reconnect, conversation continues exactly where it left off. Requires a live session.
7. **Phone reboot, same session** *(semi)* — reboot phone, run one command, back in the same session. Local state preservation is automated; live reattach needs a session.
8. **Cost within budget** *(semi)* — a month of typical use stays within ~$5–15. Instance-hours calculation is automated; the monthly observation is manual.

## Agent continuity (Goal 3)

9. **Background task completion** *(semi)* — give the agent a multi-step task, disconnect 30+ min, reconnect: work progressed; checkpoints (commits) exist. Needs a live session.
10. **Auto-save while disconnected** *(semi)* — changes push to the session branch on schedule even while nobody is attached. Needs a live session.

## Reliability (Goal 4)

11. **No data loss on bad networks** *(semi)* — switch Wi-Fi→cell mid-session; no work lost, no orphaned tasks/zombie sessions. Needs a live session.
12. **State visible at a glance** *(automated)* — one command shows session status: up/down, branch, last activity, agent state.
13. **Clean teardown** *(automated)* — `--stop` does a final save/push, then tears down; no orphaned resources. Mock API test verifies DELETE is sent and local state removed.
14. **Idle-timeout trap is gone** *(automated)* — nothing kills a session at 5/15 minutes anymore.

## Ergonomics (Goal 6)

15. **< 30 seconds to coding** *(automated)* — from running the command to inside opencode, on a warm instance. Same timing harness as validation #1, tighter budget.
16. **Dictation works** *(manual)* — a dictated multi-word prompt flows through the terminal via OS dictation with no special handling.

## Guardrails

17. **Never on main** *(automated)* — all work happens on session branches; main stays clean.
18. **Helpful errors** *(automated)* — wrong/no args, expired config, API down: all give actionable messages, no silent hangs.
19. **Reattach from a second device** *(semi)* — phone + laptop can attach to the same session; the second attach is graceful. Needs a live session.
