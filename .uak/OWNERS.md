# Shared-file owners

One writer per shared file. Others ask the owner with `uak msg ID --kind request`. Patterns are relative, with no spaces; directories end in `/`.
An owner is not a prerequisite for everyone: consumers work on published contracts and mocks. To transfer ownership, open a PR to main.
The map (`Workspace/Map`) and the 3D models (`ReplicatedStorage/Assets`, `assets/*.rbxm`) belong to the human who builds them in Studio: agents never edit them.

| Pattern | Owner task |
|---|---|
| default.project.json | AS-001 |
| rokit.toml | AS-001 |
| wally.toml | AS-001 |
| selene.toml | AS-001 |
| stylua.toml | AS-001 |
| src/server/init.server.luau | AS-001 |
| src/client/init.client.luau | AS-001 |
| src/client/UIController.luau | AS-001 |
| tests/init.luau | AS-001 |
| .github/workflows/ | AS-001 |
| .uak/PROJECT.md | AS-001 |
| src/shared/Types.luau | AS-002 |
| src/shared/Remotes.luau | AS-002 |
| src/shared/Config/ | AS-002 |
| src/shared/Theme.luau | AS-004 |
| src/client/ui/kit/ | AS-004 |
| docs/DESIGN.md | AS-004 |
