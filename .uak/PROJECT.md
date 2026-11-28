# PROJECT · Abyssal Salvage (marathon mode)

> The project constitution. Humans change it by reviewed PR. uak reads the last block from the remote `main`.

## Purpose
A Roblox fishing game on a shared map (extraction fishing, mutation RNG, showing catches off) that hooks a new player in their first minute and survives going viral: no lost data, no exploits, smooth full servers on phones. Design: `docs/GDD.md`; spec: `docs/specs/001-abyssal-salvage-v1/`.

## Non-negotiable principles
1. Secure and private by default: least privilege, personal data encrypted and minimized.
2. Nothing reaches `main` without green CI and human CODEOWNERS approval.
3. Every decision that is costly to reverse has an ADR.
4. The server is the authority: the client never decides a catch, a weight, a price or a currency change.
5. Player data is never lost: UpdateAsync, a session lock, versioned profiles with tested migrations.

## Non-functional requirements (measurable)
| Attribute | Target | Measured by |
|---|---|---|
| Server performance | heartbeat ≥ 55 FPS with 30 players | Creator Dashboard · playtest |
| First catch | ≤ 60 s from join for a new player | AnalyticsService funnel |
| Data | zero lost profiles | DataService errors · support reports |
| DataStore | within the per-server request budget at 30 players | Creator Dashboard |
| Client | playable on a low-end phone (memory, 44 px touch targets) | playtest on a phone |
| Tests | every rule in src/shared/ covered by a Lune spec | `lune run tests` in CI |

## Environments and ownership
| Env | URL | Deploys | Secrets in |
|---|---|---|---|
| test place | `<place ID>` | a human (`scripts/publish-place.sh`) | ROBLOX_API_KEY in the human's shell / CI secrets |
| live place | `<place ID>` | a human, on a release (`--live`) | same |

CODEOWNERS: `<paths → people>` · On-call: `<person>` · Runbook: `docs/runbook.md`.

## Executable config
```text
Mode: marathon
Backlog-Proposed-Epoch: 0
Backlog-Approved: yes
Autonomy: yes
Auto-Merge: no
Review-Mode: claims
Plan-Channel: main
Freeze-Epoch: 0
Lease-Seconds: 14400
Review-Lease-Seconds: 86400
Events-Per-Session: 150
Checkpoint-Percent: 60
Merge-Lease-Seconds: 1800
Merge-Wait-Seconds: 180
Max-Parallel-Subagents: 3
Opus-Subagents-Per-Session: 4
Pace: auto
Subagent-Hard-Cap: 4
Strong-Hard-Cap: 4
Subagents-Per-Session: 30
Subagents-Per-Machine: 6
Subagent-Burst-Per-Minute: 6
Max-Worktree-Agents: 4
Blackbox: on
Additive-Paths: -
Test-First: yes
```
