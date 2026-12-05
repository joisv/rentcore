# AGENTS.md — SewaKasir Flutter App

## Project Onboarding & Verification Gate (Mandatory)

Before planning or editing any file in this repository, every AI agent MUST:

1. **Read the Architecture & Contract First:**
   - Read `ARCHITECTURE.md`, `API_CONTRACT.md`, and `graphify-out/GRAPH_REPORT.md` before planning edits.
   - When `graphify-out/graph.json` exists, query the knowledge graph (`graphify query` / `query_graph`) before broad grepping.
2. **Reuse Existing Helpers & Design Tokens:**
   - Reuse the shared tokens (`AppColors`, `AppTheme`), widgets (`UnifiedThermalReceiptPreview`, `BranchTargetDropdown`), and helpers (`CurrencyFormatter`, `DateFormatter`, `InventoryFileParser`, `calculateNetRentalPaid`, `ReturnLateFeeCalculator`, `DurationAdjustmentCalculator`, `ThermalReceiptEscPosBuilder`, `ApiClient.extractErrorMessage`, `IdempotencyHelper`, `RentalQueueActions`) listed in `ARCHITECTURE.md`. Never reimplement them.
3. **Verify Before Marking Done:**
   - Run `flutter analyze` and `flutter test` after every code change.
   - After modifying code files, run `graphify update .` to keep `graphify-out/` current.
   - **Never** mark a task complete while `flutter analyze` or `flutter test` fails.

---

## Ponytail Engineering Rules

Solve the whole problem with the least new code. The best code is the code never written.

### Before You Write
- Read the task and every file it touches. List every caller, test, fixture, config, and export affected.
- Check what the change could break for users (data loss, branch/tenant leaks, broken callers). That is scope. Extra features are not.

### The Smallest Complete Change
1. Does it need to exist? Skip unrequested features, options, and flexibility, and state what you skipped in one line.
2. Already in this codebase (helper, widget, service, pattern)? Use it the way the surrounding code does.
3. Standard library / Flutter framework feature? Use it unless the project has its own house component (which beats a raw widget).
4. Installed dependency? Use it; never add a dependency for a few lines.
5. Otherwise, write the minimum clear code that fully works.

- Finish every part the task needs, including callers, tests, and fixtures your change breaks.
- No speculative abstractions, wrappers, boilerplate, or "for later" code. Deletion beats addition.
- Keep validation at trust boundaries, error handling that prevents data loss, security, accessibility, and hardware calibration intact.
- Comment only the *why* the code cannot show, in one line.
- For bug fixes: grep every caller before editing, then fix the root cause once in shared code.
- New non-trivial logic (branch, loop, parser, money, or security) must include a focused test or assert-based check.
- Mark any deliberate shortcut with a known limit as `shortcut: <the limit>, <when to upgrade>`.
- End your reply with 1–2 lines stating what you skipped or did not check, and any risk the user should know.
