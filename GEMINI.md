# Gemini CLI / ACP — BAKE V2 Instructions

@./AGENTS.md
@./docs/architecture/V1_TO_V2_MIGRATION_MAP.md

## Gemini-Specific Workflow & Environment
- **Plan First:** Begin every phase or node task in Plan Mode (`gemini --approval-mode=plan` or `/plan`). Verify existing Swift/C++ signatures first and surface any spec ambiguities under *Open questions* rather than guessing.
- **Xcode MCP vs. Headless CLI:**
  - Inside terminal sessions while Xcode is running, use the `xcode-tools` MCP server (`xcrun mcpbridge`, inspectable via `/mcp list`) for live diagnostics.
  - For raw shell builds, pass `-derivedDataPath /tmp/bake-dd-<branch-slug>` to `xcodebuild` to avoid contending with Xcode's active DerivedData.
- **V2 UI Override:** Ignore V1 Dual-Surface (`P1`/`P2`) card-flip patterns in older `BakeCanvas` files; follow `docs/architecture/V1_TO_V2_MIGRATION_MAP.md`.
- **Verification:** Execute `./Tools/verify-branch.sh` and paste the command summaries verbatim into `reports/YYYY-MM-DD-gemini-<slug>.md` before finishing.