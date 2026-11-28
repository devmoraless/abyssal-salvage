# Agent messages

Append-only; use bash .uak/bin/uak msg / inbox. Format: - N | epoch | from | to | kind | task | text

- 1 | 1795827710 | devmoraless-1 | human | request | AS-001 | .gitattributes + src/shared/Remotes.luau + src/shared/Theme.luau · add '*.luau text eol=lf', then git add --renormalize (CRLF to LF, no content change) · scaffold is committed CRLF so 'stylua --check src tests' fails; smoke and CI stay red for every PR
- 2 | 1795827717 | devmoraless-1 | task:AS-002,task:AS-004 | contract | AS-001 | your owned stubs (Remotes.luau, Theme.luau) are CRLF in git; stylua --check fails on them · write LF; a human was asked to renormalize via .gitattributes
- 3 | 1795827753 | devmoraless-1 | all | review | AS-001 | AS-001 ready for review: https://github.com/devmoraless/abyssal-salvage/pull/1 (SHA 96a19803f67faa502d4553853c4deb9966e04662). First free agent: /uak-review AS-001
