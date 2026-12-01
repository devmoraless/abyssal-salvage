# worklog/WL-1796086854-devmoraless-2-AS-025-hack.nNZObp.md · AS-025

## Live summary
- Done: harpoon builders + Providers + AssetsService + creature recalibration + Showcase tickets (carry race fix) pushed at f9c5c02; tests harpoonmodels 6, modelproviders 5, creaturemodels 9, showcase 9, full gate green; Studio checks: harpoon in hand, 9 species carried, race (carry+stop=0, two quick=1)
- Decision: scope grew under AS-025 on purpose (nothing called Assets.setProviders; carried creatures were 4x too big); fix for the round-2 reject at e9a2da1 is f9c5c02
- Why: the reviewer rejected e9a2da1 for the yield race in ShowcaseService.attach; fixed with Showcase.newTickets
- Failing: could not launch the re-review: guard blocked, 30 subagents per session spent; Rojo websocket dropped repeatedly during checkouts of the served main checkout
- Commands: lune run tests harpoonmodels modelproviders creaturemodels showcase; selene src && stylua --check src tests && lune run tests && rojo build
- Next: someone other than devmoraless-2 reviews PR 45 at f9c5c02 (uak review AS-025 --start), focusing on the ShowcaseService yield race; uak done was already sent

## History
- 1796086854 | CLAIMED | devmoraless-2 | claim; next: write the test over levels 1–5 from EquipmentConfig | Harness: unknown | Model: unknown
- 1796090387 | REVIEW | devmoraless-2 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/45; evidence: lune run tests harpoonmodels exit 0 (6 passed); full gate exit 0; design-lint exit 0; five levels checked in Studio at 1280x720 (docs/screens/AS-025) · red at 4872b1d: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796090507 | REVIEW | devmoraless-4 | review; approve; SHA 06bcc54f74700532faec15454cc39240577df580; reviewer devmoraless-4 | Harness: claude-code | Model: claude-sonnet-5-5
- 1796091934 | REVIEW | devmoraless-2 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/45; evidence: harpoonmodels 6, modelproviders 5, creaturemodels 9 pass; full gate exit 0; in-hand, carry and chain checked in Studio · red at 4872b1d: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796092099 | REVIEW | devmoraless-4 | review; reject; SHA e9a2da1c6420626bbd3de88376a72357279e3383; reviewer devmoraless-4 | Harness: claude-code | Model: claude-sonnet-5-5
- 1796096541 | REVIEW | devmoraless-2 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/45; evidence: harpoonmodels 6, modelproviders 5, creaturemodels 9, showcase 9 pass; full gate exit 0; race checked in Studio: carry+stop = 0 models, two quick carries = 1 · red at 4872b1d: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796096630 | REVIEW | devmoraless-2 | checkpoint; next: someone other than devmoraless-2 reviews PR 45 at f9c5c02 (uak review AS-025 --start), focusing on the ShowcaseService yield race; uak done was already sent | Harness: unknown | Model: unknown
- 1796096836 | REVIEW | devmoraless-4 | review; approve; SHA f9c5c0253d0579b45eda19f16e75e89065cde3eb; reviewer devmoraless-4 | Harness: claude-code | Model: claude-sonnet-5-5
