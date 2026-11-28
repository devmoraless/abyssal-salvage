# Existing tests a human allowed to change (uak allow --tests)

Append-only. Format: - ID | epoch | human | reason. Why: a test is a spec; changing one is a human decision.

- AS-034 | 1795841400 | david | old expectation was the defect
- AS-035 | 1795844602 | david | CastRefused is a new remote: add it to the pinned list in remotes_match_the_plan_table. Also in scope, by the human: after a SubmitExtraction timeout the client sends CancelFishing (first item of AS-037)
