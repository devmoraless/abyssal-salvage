# worklog/WL-1796068247-devmoraless-5-AS-028-hack.yG1G3N.md · AS-028

## Live summary
- Done: lune run tests generatedprops exit 0 (6 passed); full gate exit 0; design-lint exit 0; 13 models generated, measured under budget, judged in Play · red at 5fcf89b: exit 1 (no assertion line recognized: the reviewer reads the log)
- Decision: ids: Harpoon_1..5 + SellNPC, UpgradeNPC, GlobalTotem (from MapLayout) + MerchantBoat, Crate, Barrel, Crane, LampPost; MapLayout places none of the last five yet
- Why: the task lists them but the map has no pieces for them
- Failing: none
- Commands: lune run tests generatedprops
- Next: Integrated in main: 771c2cd8f6042715a7d77c67fb0e1f6a57f55895 (recorded by devmoraless-2)

## History
- 1796068247 | CLAIMED | devmoraless-5 | claim; next: generate Harpoon_1 and compare it with the AS-026 sample against `STYLE.md` | Harness: unknown | Model: unknown
- 1796068403 | CLAIMED | devmoraless-5 | checkpoint; next: generate the 5 harpoons then the 8 props in Studio (34872 not needed), apply the AS-027 color lesson, 3-try cap per model | Harness: unknown | Model: unknown
- 1796073809 | REVIEW | devmoraless-5 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/40; evidence: lune run tests generatedprops exit 0 (6 passed); full gate exit 0; design-lint exit 0; 13 models generated, measured under budget, judged in Play · red at 5fcf89b: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796073932 | REVIEW | devmoraless-4 | review; approve; SHA 3fb707b49431b596a5e66c10f29985923d91a58f; reviewer devmoraless-4 | Harness: claude-code | Model: claude-sonnet-5-5
- 1796074163 | INTEGRATED | devmoraless-2 | integrate; recorded by devmoraless-2; PR https://github.com/devmoraless/abyssal-salvage/pull/40; merged 771c2cd8f6042715a7d77c67fb0e1f6a57f55895; proof ancestry | Harness: claude-code | Model: claude-sonnet-5-5
