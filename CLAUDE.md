# Claude Code — BAKE V2 Instructions

@AGENTS.md
@docs/architecture/V1_TO_V2_MIGRATION_MAP.md

## Claude-Specific Workflow & Environment
- **Plan First:** Start infrastructure phases and new nodes in Plan Mode (`Shift+Tab` or `claude --permission-mode plan`). Inspect existing types before proposing edits, list open questions explicitly, and wait for approval before writing code.
- **Xcode MCP vs. Headless CLI:**
  - When Xcode is open, prefer the `xcode` MCP server (`xcrun mcpbridge`) for structured file/line diagnostics and targeted builds.
  - When running `xcodebuild` via Bash in a terminal or git worktree, isolate DerivedData per branch (`-derivedDataPath /tmp/bake-dd-<branch-slug>`) so headless builds do not lock Xcode's live workspace index.
- **V2 UI Override:** Do not copy V1 Page 1 / Page 2 (`P1`/`P2`) card flips or card-face `mod.<param>` pin spawning from legacy views in `BakeCanvas`. Follow `docs/architecture/V1_TO_V2_MIGRATION_MAP.md`.
- **Verification:** Run `./Tools/verify-branch.sh` and paste its complete output into your branch report (`reports/YYYY-MM-DD-claude-<slug>.md`) before marking a task complete.