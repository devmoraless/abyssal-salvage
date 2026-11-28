# DECISIONS

Coordination decisions on the claims branch.
Why: a reversible option after 15 min keeps work moving.
- 1795831698 | AS-004 | No visual direction selected | Why: Human selection requires desktop and phone Studio captures
- 1795833027 | AS-007 | advisor pass instead of the blocked security-reviewer; fixes in a8d35bd | Why: Opus subagent budget spent on AS-005 under pace conserve; guard blocks it and only a human can raise it
- 1795833573 | AS-007 | Vector3 read through pcall on X Y Z; strikes expire in 120 s | Why: formal security review found every honest cast refused; tests only used tables
- 1795835193 | deadline decision/AS-007-1795833845/1795834745 | REVERSIBLE_AND_LOG | Option: Merge as is; the bite difficulty still identifies the species and cancelling after a bite is free. Follow-up task after the merge: banded difficulty per rarity tier and/or a recast cooldown after a cancel from the bite state; Why: The owner chose option A. Both reviewers agree it is an economy and monetization risk, not a server-integrity one; monetization IDs are still 0 so no revenue is exposed yet; no money, accounts, publishing or scope expansion.
- 1795837115 | AS-004 | Directions are Theme variants switched in place by Theme.select; the human picks from Studio captures, then the other two are deleted | Why: AS-004 needs a human to pick the look; Josue's 3 prototypes were only on his machine and were never pushed, so this restarts from his three names
- 1795841400 | allow | david | test change: AS-034 | Why: old expectation was the defect
- 1795842758 | AS-029 | Cooldown check sits right after busy in Fishing.cast; added read-only Fishing.cooldown(key) and retryAfter in the refusal; leave clears the cooldown | Why: Task says a cast during the cooldown is refused and is not a strike; busy already precedes payload checks
- 1795843479 | AS-014 | endsAt on Workspace:GetServerTimeNow; summon never moves the 30 min grid and stacks 10 min without cap; reds mixed from Theme.color.danger, no Color3 literal | Why: Types.luau names no clock; the task did not settle overlap or a cap; design-lint rejects Color3 outside Theme
- 1795844418 | AS-035 | Stopped before writing code: existing test remotes_match_the_plan_table pins exactly 24 RemoteEvents, so declaring CastRefused breaks it; tests only grow, a human must allow it (msg #52 to human) | Why: tests/config.spec.luau:158 assert(count(Remotes.events) == #events); the events list at 127-152 has no CastRefused
- 1795844602 | allow | david | test change: AS-035 | Why: CastRefused is a new remote: add it to the pinned list in remotes_match_the_plan_table. Also in scope, by the human: after a SubmitExtraction timeout the client sends CancelFishing (first item of AS-037)
