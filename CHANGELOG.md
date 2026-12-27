# Changelog

All notable changes to this project are documented here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and release versions use semantic versioning tags.

Historical release notes before this file was introduced remain in [GitHub Releases](https://github.com/HuyNong/agent-skills/releases).

## [Unreleased]

## [2.12.0] - 2026-12-27

### Added

- `paseo-plan-fleet` 2.6.0: coordinator control-plane decomposition — one reconcile protocol now supports both persistent attended/manual coordination and stateless orchestrator cycles. Launch matrices carry `fleet-pregrant/v1` role-scoped pre-grants derived from each plan's mutation surface, with explicit permission-posture disclosure and honest prompt-contract-versus-runtime-enforcement boundaries. Lifecycle events (verifier spawn/gate/verdict/ship-or-completion/re-verification/sibling-main movement/convergence/close-out) are specified as idempotent external-state transitions, judgment redirects and force operations remain owner escalations, and merge-ready convergence must be emitted through an owner-visible notification channel. The change responds to fleet pilot evidence that permission round-trips do not decay and convergence had no notification path, and to production automation pressure toward bypass mode: bypass remains an explicit per-plan risk acceptance, never the silent default, because it removes mediation rather than scoping it.

## [2.11.0] - 2026-12-27

### Security

- `paseo-plan-fleet` 2.5.2: force-operations are escalation alarms, always — any permission request or agent action involving force-adding gitignored paths (`git add -f`), `--no-verify`, force-push, history rewrite, or deletion outside the agent's own worktree now requires explicit owner sign-off with the reason stated, regardless of any coordinator-approval policy or launch-matrix grant in force. Production evidence motivating this: a verification-only pilot fleet force-committed 11 intentionally-gitignored `plans/` artifacts because the plan cited tracked legacy plans as precedent — and the violation slipped authoring, structural validation, adversarial red-team, coordinator permission review, and independent verification, because every layer treated the `-f` flag as routine while the actual convention lived in `.gitignore`, outside every layer's evidence base. The same mechanism had already placed 28 legacy plan files on main across four prior merges undetected. Force flags exist to override deliberate repo intent; needing one is prima facie evidence of fighting the repository, so the correct response is to surface it, never to facilitate it.

## [2.10.0] - 2026-12-13

### Added

- `pr-review-loop` 1.5.0: `--critical-reserve` (default 2) — a small lifetime push allowance that unlocks only after the general `--max-pushes` budget is exhausted and only for critical-class findings, so a lane never ends with a known verified critical defect unfixed while the nit-chasing bound stays hard. Production evidence motivating this: a review loop on a heuristic-static-analyzer PR consumed its 5-push budget across early rounds (5% HIGH density), then the highest-value rounds arrived (24% HIGH density — real query-string bypass holes) with nothing left; the budget was severity-blind and first-come-first-served.
- `pr-review-loop` 1.5.0: realistic-input routing test — blocking classification now requires impact on inputs that plausibly occur in the codebase as it exists or in normal operation; technically correct findings triggered only by hypothetical future patterns or adversarial author manipulation downgrade to non-blocking hardening, with explicit verification (grep for live instances) before accepting a blocking classification. Guardrails, linters, and CI checks are documented as not-security-boundaries: bypasses requiring adversarial authors are hardening, holes reachable through ordinary accident stay blocking.
- `pr-review-loop` 1.5.0: terminal disposition pass — the budget bounds pushes, never replies; before any budget-exhaustion escalation the loop now completes a reply-only disposition pass over all pending feedback so escalation cites digested verdicts instead of raw review text.


## [2.9.0] - 2026-12-12

### Added

- `pr-review-loop` 1.4.0: `PR_LOOP_CHECK_REQUIRE_ALL` — space-separated EREs where each pattern must independently match at least one present context before `ci` may be green, closing the conjunction hole in the single-regex `PR_LOOP_CHECK_REQUIRE` (which only expresses at-least-one-match semantics). Production evidence motivating this: an OCR reviewer context completed in 9 minutes while CI lane contexts registered only after 20+ minutes — with a single required regex satisfied by whichever context posted first, `ci` read green with mandatory evidence absent, and a gate escalated on a false premise. Missing patterns are reported per-entry in `required_missing_patterns`.


## [2.8.0] - 2026-12-10

### Fixed

- `pr-review-loop` 1.3.0: closed the non-convergence hole proven by a 7-hour production pilot (17 pushes against 30-90 minute CI latency). The loop now enforces push-cadence discipline (head freeze after each push until checks reach a terminal state), loop-owned blocking/non-blocking feedback routing that forbids nit-driven pushes, convergence mode once checks are green on a static head, explicit non-convergence detection after 2 consecutive all-non-blocking re-review rounds, and a hard `--max-pushes` budget (default 5) that escalates with evidence instead of looping forever. Marginal hardening on CI-green code now prefers push-back or deferral, and worthwhile non-blocking findings are deferred to a follow-up issue rather than chased per-nit.
- `pr-review-loop` 1.3.0: thread resolution is no longer blanket-forbidden in the loop's own boundary text; it is delegated to `pr-review-respond`'s resolution authority flow for verified-fixed threads, matching the pilot-validated behavior.


## [2.7.0] - 2026-12-09

### Security

- `paseo-plan-fleet` 2.5.1: cook and verifier profiles now default to non-bypass Devin profiles; permission-bypass profiles require explicit owner selection, and git hook bypasses require explicit per-commit owner approval plus manual-suite evidence.
- `pr-review-loop` 1.2.0: autonomous fix+push mode is now trust-gated for public or unknown-provenance feedback surfaces, with explicit `--trusted-autonomy` opt-in and stronger boundaries against instructions embedded in review text.

### Changed

- README now documents validation tiers, live GitHub sandbox boundaries, runtime dependency installation implications, Paseo requirements, and the release checklist.

## [2.6.0] - 2026-12-09

### Added

- `paseo-plan-fleet` 2.5.0: classification-based merge gate for repos with degraded CI, including causal evidence classes, positive-proof techniques, mandatory issue filing, and independent gate re-verification.
- `paseo-plan-fleet` 2.5.0: controller-to-subagent message-passing classification protocol for INFO, REDIRECT, and CRITICAL messages, with interrupt-mode enforcement and commit hygiene requirements.
- `paseo-plan-fleet` 2.5.0: proportional Tier-M/Tier-S verification policy for micro-changes, including hard eligibility criteria, proof-design review, escape hatch, and upgrade-only tier changes.
- Regression contracts for `pr-feedback-state.sh` covering check API failure modes, lazy CI registration, required contexts, baseline/new/ack handling, and feedback filtering.
- Installer matrix coverage for independent installation and removal of `paseo-plan-fleet`.
- Self-containment regression coverage rejecting machine-specific paths in distributed skill instructions.

### Fixed

- `pr-review-loop`: commit status and check-run API failures now fail closed with the underlying GitHub or transport error visible instead of being hidden, corrupted into `jq` errors, or reported as an empty check state.
- `pr-review-loop`: previously meaningful or required check contexts missing from the current head now keep CI classified as `pending` instead of being reported as `none`.
- `paseo-plan-fleet`: examples now match the live Paseo MCP contracts for object-map labels, required workspace isolation, and client-side label filtering.
- `paseo-plan-fleet`: composed PR-review skills are resolved through the consuming runtime's skill catalog rather than machine-specific installation paths.
- `paseo-plan-fleet`: repository-specific hard-coded check commands are replaced by explicit resolved-check-command substitution.

### Changed

- README now distinguishes independent installability from runtime composition and documents cross-skill dependency requirements.
