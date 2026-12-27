---
name: paseo-plan-fleet
description: Run a multi-plan rollout end-to-end — optionally forging plans first (brainstorm → decompose → author → validate → red-team, in-session subagents, no worktrees), then executing them as a fleet of Paseo worktree cook agents with sign-off gates, independent verification, ship policy, merge verification, and plan-state sync-back. Use when the user wants to cook/run plans in parallel workspaces, dispatch plan implementation to paseo agents, manage a multi-plan rollout, or go from an intent all the way to merged PRs.
compatibility: Requires the Paseo CLI and daemon with worktree-capable agents.
license: MIT
metadata:
  author: HuyNong
  version: "2.5.2"
---

# Plan Fleet

The **fleet coordinator** is a control-plane role, not a session type. It may be executed by a persistent attended session (**manual mode**) or by a stateless orchestrator running periodic reconcile cycles (**automation mode**). Both modes execute the same reconcile transitions against external state; in-session memory is never authoritative. Manual mode is the fallback when no orchestrator exists, not a second protocol. Two stages, one seamless run:

- **Forge** (optional front stage, in-session subagents, no worktrees): intent → brainstorm → decompose → author → validate → red-team → adjudicated plans on disk.
- **Fleet** (worktrees): preflight → launch matrix → cook → gates → verify → ship → owner merges → close-out.

Unit of work: **1 plan = 1 worktree = 1 branch = 1 cook agent = 1 verifier = at most 1 PR.**

Coordinator work decomposes into exactly three classes: launch-scoped permission authority, mechanical lifecycle reconciliation, and owner-escalated judgment interrupts. The rest of this skill uses those meanings precisely: there is no routine mid-flight permission adjudication; mechanical lifecycle events are reconciled; judgment redirects escalate. The optional forge front stage remains an in-session planning capability; dual-mode control-plane execution begins once durable plans exist and enter preflight/launch, so automation mode is not required to replicate `run_subagent` forge behavior.

Do NOT use for: a single small plan with no gates (cook in-session or `ak:vibe`); headless multi-runtime jobs (`ak:orchestrate`); authoring one standalone plan with no execution intent (`ak:plan` alone).

## Inputs

Entry modes:

- `fleet plans/<slug>…` — plans already exist → start at §1.
- `fleet --forge "<intent>"` — run §0 Forge first, continue seamlessly into §1→§8.
- `fleet --forge-only "<intent>"` — stop after red-team + validate (plans for a later run).
- `--no-redteam` — skip §0.5–0.7 (owner's call; red-team is on by default for a reason).

Knobs (fleet stage):
- **`--ship`** per plan — unlock push + PR + babysit. **Default: commits-only.** Without it the agent must not push.
- **`--gate relay`** — the coordinator control plane relays externally recorded owner decisions to gated agents. In manual mode the owner may answer in-session, but the decision is transcribed into durable state before relay; in automation mode the orchestrator consumes its declared owner-decision input. Silence is never a decision. **Default: owner-direct** (owner chats with the agent inside its workspace; coordinator only tracks reports).
- **`--profile <name-or-provider/model>`** per plan — the cook runtime: a named profile (preferred — it carries tuned `settings`) or a bare `provider/model` such as `devin/swe-2-high`, `claude/opus`, `codex/gpt-5.4` (materialize via `inspect_provider`, never guess IDs). **Default: the strongest available non-bypass Devin profile.** Permission-bypass or relaxed-permission profiles require explicit owner selection for that plan and must be disclosed in the dispatch report; never choose them merely because they are strongest or available. Risky/irreversible plans → supervised.
- **Fleet slug** (optional) — short program name used for agent labels and the status board.
- **`--verify-profile <name-or-provider/model>`** (optional) — same forms for the verifier. **Default: Devin** (same as cook). Choose a different-family profile deliberately when you want adversarial distance — it's a trade-off, not the default.

### Choosing agents

- The cook agent is **always a fresh zero-context agent** — it never "is" whoever wrote the plan. Plan files + prompt template are the entire handoff contract; authorship is irrelevant by design.
- Pick profiles per plan: strongest for hairy plans, cheaper for mechanical ones, **supervised for risky/irreversible** plans.
- Prefer a **different model family between planner and cook** on subtle/adversarial plans — same-family shares blind spots (mirrors ak-orchestrate's arbiter rule).
- Cook and verifier both **default to the strongest non-bypass Devin profile**. A different-family verifier catches correlated errors better — opt into it via `--verify-profile`, don't let it happen by accident.
- Bare `provider/model` loses tuned settings (`modeId`, `thinkingOptionId`, features like Codex `fast_mode`) — prefer the named profile when one exists for that provider.
- Providers differ on permission modes and on which repo skills they discover — the cook prompt treats plan files as the authority regardless, so runtime choice can't weaken the contract.
- Want the plan's *authoring* agent to continue in a worktree instead? That's `paseo-handoff` + a workspace, not this skill.
- Want a specific *already-running* agent to take over? That's the RESUME path in §3 — never spawn a duplicate for an existing workspace.

## 0. Forge — in-session subagents, no worktrees

Runs in the coordinator's own session via `run_subagent`. Nothing pushes, no Paseo workspaces — the only durable output is `plans/<slug>/` dirs in the source checkout.

### 0.1 Intake — lock the outcome

- Capture desired outcome, constraints, non-goals, acceptance criteria (use `ak:brainstorm` when installed). Vague intent → interview the owner; never author plans on fuzzy scope.
- A forge may conclude **no plans needed** — report and stop; that's a valid result.

### 0.2 Decompose — plan boundaries

- Split the outcome into plan units: coherent scope, independently shippable, **decomposed along file-ownership lines** — two plans sharing hot files is tomorrow's merge conflict.
- Mark `blockedBy` edges here, not later.
- **Scope gate**: present the boundary table (slug | scope | files touched | depends-on) — owner confirms plan count + boundaries before any authoring. This is the cheapest place to kill a bad split.

### 0.3 Author — one plan dir per unit

- Author `plans/<slug>/plan.md` + `phase-NN-*.md` per repo conventions (`ak:plan` when installed; slug `YYMMDD-HHMM-<kebab>`).
- May run as parallel author-subagents — each owns exactly one plan dir (disjoint files → safe).
- Phase files carry context, requirements, files, steps, validation, risk, rollback — the future cook agent gets zero other context, so the plan must be self-contained.

### 0.4 Validate

- `ak plan validate plans/<slug>` per dir — structural gate before spending any review effort.

### 0.5 Red-team — parallel adversarial review

- One read-focused subagent per plan (`subagent_explore` or a strong reviewer profile), background-parallel.
- Stance is adversarial, not editorial: hunt premise failures, wrong counts, dead code assumed live, missing blast radius, unsafe defaults, wire-contract drift. Every finding cites verified `file:line` — vibe findings get discarded.
- Output to `plans/<slug>/reports/redteam-<date>.md` + a severity-ranked reply.

### 0.6 Adjudicate — owner decides dispositions

- Coordinator presents findings + recommended dispositions (accept / modify / reject per item, severity-ranked) — same compute→propose→confirm pattern as the launch matrix.
- Owner confirms wholesale or per-item. Rejected findings get a one-line reason recorded.

### 0.7 Apply + re-validate

- One apply-subagent per plan (write access; disjoint plan dirs) implements accepted findings surgically and appends the `## Red Team Review` table to `plan.md` — the cook prompt treats it as binding.
- Re-run `ak plan validate` — must pass before the plan enters the launch matrix.
- **Premise-fatal finding** (plan built on a wrong assumption) → back to §0.2 for that unit, or drop it. Don't patch a rotten plan.

**Forge → fleet seam**: surviving plans are validated + red-teamed, so §1 preconditions hold by construction. The launch matrix still computes — and still needs owner confirmation — before any workspace spawns.

## 1. Preconditions

Refuse to spawn until all hold:

1. Each plan passes `ak plan validate plans/<slug>` (or the repo's equivalent).
2. Read `paseo.json` at the repo root. Extract `scripts` (checks, sync-plans), `worktree.setup`/`teardown`, and `metadataGeneration` conventions — they parameterize everything below. If absent, ask the owner for the equivalents (check command, sync command, branch/commit/PR conventions).
3. Read each plan's `## Red Team Review` (if present) and extract the 2–4 most critical corrections — they go verbatim into the cook prompt.
4. Build the fleet status board and present launch order to the owner.
5. Establish the control-plane notification path before launch. In manual mode an attended session may notify the owner directly while the owner is present. In unattended automation mode there must be an owner-visible external channel for `awaiting-owner`, `needs-owner`, and `ready-for-merge` notifications; if none exists, hold the fleet or fall back to manual mode. A session transcript is not a notification for an absent owner.

### Fleet coordination record

For each launched plan, maintain a durable coordination record. The default manual-mode location is `plans/<slug>/reports/fleet-coordination.md` in the source checkout, created when the launch matrix is confirmed. It is operational fleet state, not a product artifact.

The record has three minimum sections: `Launch row` (canonical confirmed matrix text; its SHA-256 matrix fingerprint; owner confirmation source/time; plan, branch, cook/verifier profile/provider/model/settings/spawn-mode summaries, role permission postures, ship/gate/tier choices, merge-order/hotspot notes; and active executor mode/identity), `Transition receipts` (append-only, keyed by transition key, with evidence/action/delivery/result/time), and `Owner decisions and escalations`. An automation orchestrator may use its own durable store instead of this file only when the same fields are durable, inspectable, and attributable to the owning plan. In-session memory and chat history never qualify.

The record is a receipt and audit log, not a replacement for stronger external truth. If it conflicts with git, forge, Paseo, or plan-file evidence, investigate and reconcile the conflict rather than overwriting reality. Do not run manual and automation executors actively against the same plan at the same time: handoff means the old executor stops acting before the new executor starts. This is a protocol rule, not a claim that the markdown file implements distributed locking.

## 2. Preflight scan (once per program)

1. **File-overlap scan** — collect "Related Code Files"/file lists from every phase file of every plan, intersect across plans. Overlaps → warn the owner AND inject ownership boundaries into both prompts ("files X–Y are owned by plan Z — do not touch"). Owner decides whether to serialize.
2. **Shared-hotspot files** — files that collide even without plan-level overlap: `go.mod`/`go.sum`, changelogs, docs indexes, workspace manifests, migration sequences. Two plans touching them → declare merge order upfront and arm the rebase protocol (§6).
3. **External-env parking lot** — scan plans for staging/prod access, secrets, env profiles, seed data, Grafana/baseline windows. Worktrees cannot reach these (gitignored env, no credentials). Enumerate them as owner items at kickoff — never let an agent discover them mid-flight.
4. **Dependency graph** — see §7.
5. **Launch matrix** — compute per-plan knobs (below), present to the owner, **wait for confirmation**. Record the confirmed matrix — it IS the authority scope for the run; act inside it, escalate outside it.

### Launch matrix — compute → owner confirms → then spawn

Never spawn on an unconfirmed matrix. Score each plan from evidence in its files:

| Signal | Where found | Raises |
|---|---|---|
| Destructive ops (delete pkg/table, rm, migration) | phase steps | irreversibility → supervised profile + commits-only |
| Contract deltas (proto, GraphQL, HTTP wire, public API) | delta tables, phase steps | breaking surface → commits-only + owner-direct gate |
| Money/security path (payment, auth, secrets, keys) | file paths, plan goal | risk tier → strongest profile |
| Shared-hotspot files (go.mod, changelog, shared pkg) | overlap scan | merge conflict → merge order + rebase protocol |
| Sign-off item count | decision tables in plan | ≥5 → suggest `--gate relay` batch |
| External-env needs (staging, seeds, baselines) | phase steps | parked owner items; those phases stay gated |
| Phase count · file count · LOC estimate | plan size | blast radius → profile tier + verifier depth |

Knob rules:

- **irreversible OR contract-delta OR money-path** → strongest profile, **commits-only**, owner-direct gates. Never *recommend* `--ship` for these — the owner must raise it explicitly.
- **mechanical / small / no delta** → cheaper profile acceptable; `--ship` may be recommended.
- **≥5 sign-off items or several gated plans** → `--gate relay` batch review.
- **verifier** → same Devin default as cook; a different-family verifier is a deliberate opt-in (`--verify-profile`), never auto-picked.
- **overlapping plans** → recommended merge order; serialize only if the owner says so.

The matrix is a proposal, not a plan — the owner edits cells or approves it wholesale, then §3 runs. A plan added mid-run gets its own matrix row before spawning.

## Multi-host execution — remote execution hosts

Heavy lanes (cooks, verifiers) can be placed on a remote execution host (e.g. a cloud VM) while the coordinator stays on the local machine. Placement is a per-workspace/per-agent dispatch decision via the `serverId` parameter (`list_hosts` to discover). Everything else in this skill is host-agnostic — the gates, prompts, and verification protocol are identical.

### Host placement policy — dispatch-time gate

Check host availability (`list_hosts` / `paseo host ls`) before dispatching any wave, and apply these rules exactly:

1. **No execution host registered** → run everything locally, silently. This is the backward-compatible default shape — no need to ask.
2. **Host registered but OFFLINE at dispatch time** → STOP and ask the owner: start the host, or fall back to local? **Never fall back silently** — silent fallback is how the local machine gets overloaded without anyone knowing why. Present the trade-off with the question (e.g. "~1 min boot, agents come online by themselves" vs. "local resource rules serialize heavy lanes, wave takes much longer, local machine loaded for hours"). **No reply = hold.** Silence is never consent for the resource-heavy option.
3. **Host dies MID-WAVE** → **NEVER fall back to local.** Work-in-progress lives in worktrees on that host's disk; re-dispatching locally forks state into two divergent copies — the hardest kind of corruption to untangle. Pause the affected lanes and report. Remote work survives a stop/start cycle (persistent disk; sessions resumable when the provider supports session persistence) — resume when the host returns, then assess on-disk state before continuing.
4. **Uptime-aware dispatch** — cost-guardrailed hosts often carry a hard run ceiling (e.g. cloud `maxRunDuration`). Don't dispatch a multi-hour wave onto a host already near its ceiling; either confirm the ceiling with the owner or wait for a fresh boot.

### Cross-host operational facts (hard-won — do not relearn)

- **`worktreeSlug` is required for cross-host worktree creation.** `create_workspace { isolation: "worktree", serverId, ... }` without an explicit `worktreeSlug` fails with a cryptic validation error (`expected string, received undefined` on a path field). Always pass one.
- **`archive_workspace` has no `serverId` parameter** — it operates only on the local daemon. Cleanup on a remote host (archive workspace, delete merged branches, prune worktrees) must run through an agent ON that host executing `paseo workspace archive <id>` / git CLI locally. A tiny utility agent per host is the cheap pattern.
- **Queued messages survive `closed` status.** If `send_agent_prompt` returns `deliveryStatus: "queued"`, the message WILL be delivered when the agent's session revives — even if the agent shows `closed` right now. **Never spawn a replacement agent while a delivery is still queued**: the original can execute at any time, and two agents writing the same system state is a real incident (observed in production). Confirm non-delivery, or interrupt to recall, before replacing.
- **Guardrailed hosts may stop themselves — that's a feature.** Idle-stop daemons count RUNNING agents as busy; a finished wave means zero running agents, so the host stops itself and costs nothing. Corollary: the host vanishing when the fleet is done is expected, not a failure.
- **Verify a host once before trusting it with a wave.** Paseo-spawned agents run non-login shells — version-manager shims (mise/pyenv/proto) wired only into shell rc files are invisible to them. Probe: toolchain resolution in the agent's own shell, docker access without sudo, git identity, project registration on the remote daemon. One end-to-end probe lane (cross-host worktree → compile a package → commit → cleanup) is worth more than any inventory.

## 3. Spawn (per ready plan)

1. **Idempotent check first** — `list_workspaces` + `git branch -a`: if a workspace or branch already exists for this slug, resume it instead of creating a duplicate.
2. `create_workspace { isolation: "worktree", mode: "branch-off", branchName: "<type>/<slug>", baseBranch: "origin/main", title: "cook: <slug>" }` — branch naming follows `metadataGeneration.branchName` or the plan's declared branch field. **Remote placement**: add the execution host's `serverId` AND an explicit `worktreeSlug` (required cross-host — see Multi-host execution). Pass the same `serverId` on the `create_agent` call in step 5 as well.
3. **Verify setup finished, not just started** — the worktree setup script may copy gitignored dirs (`plans/`) and install deps asynchronously. Confirm the plan dir exists AND its content matches the source (check a recently-edited file or a marker like `Red Team Review`) before spawning the agent.
   - If the plan dir is missing/incomplete: top up ONLY that one dir. **Never `rm` or bulk re-copy `plans/`** — the setup script owns it and may still be writing.
4. `list_profiles` → materialize the chosen profile into `create_agent`'s `provider`/`settings`.
5. `create_agent { title: "Cook: <slug>", workspaceId, provider, settings, labels: {"fleet": "<program>", "plan": "<slug>"}, initialPrompt: <template below>, notifyOnFinish: true }`
   - `notifyOnFinish` stays **true even in owner-direct gate mode** — it is the coordinator's only guaranteed signal.
6. **Cap 3 concurrent cook agents.** Stagger additional spawns; more parallel worktrees × the check suite = CPU/token contention.

### Cook prompt template

```text
You are cooking a validated implementation plan in an isolated git worktree.

## Task
Execute `plans/<slug>/plan.md` — all phases in order, per the phase files.

## Binding context
- `plan.md`'s `## Red Team Review` section (if present) lists adjudicated findings — binding, not advisory.
- Critical corrections: <2–4 bullets copied from the findings>
- File-ownership boundaries: <overlapping files owned by other plans — do not touch; from preflight scan>

## Rules
- Commit per phase (or coherent change group): conventional commits, lowercase imperative, no trailing period, no AI/tool references.
- Before each commit run the owner-confirmed check command for affected projects: `<resolved-check-command>` (resolved by the coordinator from `paseo.json` scripts or the owner-approved equivalent). If hooks fail on environment issues (missing prek etc.), run the suite manually and stop with the hook failure evidence. Use `--no-verify` only when the owner explicitly approves a hook bypass for that commit; record the approval, manual-suite result, and reason in the report.
- Sign-off gates: at each owner-decision item, write a per-item disposition + your recommendation into the phase file, then STOP and report the sign-off list. Never apply gated changes unapproved.
- Deviation rule: if evidence contradicts the plan (dead code, wrong counts, premise failure), deviate the minimum needed, record it, report it. A large premise break → stop and escalate instead.
- Keep `status:` frontmatter and phase checkboxes in the plan files current — they are the durable state of record.
- Do NOT push, do NOT open PRs, do NOT merge, do NOT force-push or rewrite history.
<when --ship, replace the previous line with:>
- Ship policy: when all phases pass checks **and the verifier verdict is PASS or PASS_WITH_CONCERNS**, push the branch and open a PR per repo conventions (paseo.json metadataGeneration.pullRequest + the PR template), referencing the verifier report path in the PR body. Then babysit it with the `pr-review-loop` skill resolved through this runtime's skill catalog; `pr-review-respond` must be available in the same runtime. If either skill is absent, stop and report the missing dependency instead of guessing a path. Stay in the loop until DONE or BLOCKED and report the PR URL + the loop's completion report. NEVER merge — the owner merges.

## Report
End each completed turn with: commits (sha + subject), per-phase summary, deviations, sign-off list (if gated), verification results, follow-ups (production watch items, docs debt).
```

### Verifier prompt template (spawn after cook reports all phases complete)

`create_workspace { isolation: "worktree", mode: "checkout-branch", branch: "<cook branch>" }` — a clean checkout, then `create_agent` with `labels: {"fleet": "<program>", "plan": "<slug>", "role": "verifier"}`:

```text
You are an independent verifier with zero context. A cook agent claims branch `<branch>` fully implements `plans/<slug>/plan.md`. Run TWO passes.

## Pass 1 — plan adherence
1. Read plan.md + all phase files (including Red Team Review).
2. Run the owner-confirmed check command for affected projects: `<resolved-check-command>`.
3. Adversarial review of `git diff origin/main...HEAD` vs plan intent. Flag: missing scope, silent extra scope, behavior drift the plan didn't authorize, skipped/weakened tests, false claims in the cook report, gated items applied without a recorded disposition.

## Pass 2 — code quality (same diff, reviewed as if the plan didn't exist)
- Bugs and logic errors, regressions against existing callers, swallowed or ignored errors, nil/race hazards, resource leaks.
- Security-sensitive changes: secret handling, injection surfaces, authz/tenant checks, unvalidated input.
- Maintainability the checks can't see: dead code introduced, copy-paste drift, misleading names, missing handling on new error paths.
- Test quality: do new tests assert behavior or just coverage? Are failure paths exercised?

Verdict PER PASS: PASS / PASS_WITH_CONCERNS / FAIL with per-item evidence (file:line). Do NOT fix anything. Write the report to `plans/<slug>/reports/verify-<date>.md` and return it in your reply.
```

Verifier FAIL/concerns → coordinator relays findings to the cook agent via `send_agent_prompt` (it has the context to fix), then re-verifies the delta.

### Proportional verification tiers — Tier-M / Tier-S

A uniform full-pipeline lane applied to micro-changes creates a poor overhead-to-value ratio. Be honest about what is cuttable: the CI cycle itself is often irreducible because the micro-fix's purpose is frequently CI validation. The cuttable cost is the independent-verifier spawn and its coordination overhead.

Tier-M requires ALL THREE hard criteria. No partial qualification:

1. **Surface** — the diff touches only config/test/tooling files: zero product logic, zero public-contract surface.
2. **Proof** — verification is mechanically deterministic: it passes or fails without judgment. Example: run the hardened test 30 times plus mutation-proof that it still fails when broken. If evaluating evidence requires judgment, it is not Tier-M.
3. **Isolation** — no interaction effects with the surrounding system. Path-format semantics, ordering dependencies, cache-artifact contracts, and floor/threshold coupling all count as interaction effects and disqualify Tier-M regardless of diff size.

Tier-M process: single agent implements and produces the deterministic proof → PR → babysit → fast gate. The independent-verifier spawn is omitted. Compensation control: the gate authority must review the PROOF DESIGN, not merely the proof results. "Is this proof even the right proof" is precisely what an adversarial verifier would have caught, and it is the main thing Tier-M trades away. The gate must be able to say no when the proof is vacuous or misaimed.

Tier-S is the default for everything else: product logic, contracts, security surface, shared infrastructure, or ANY failed Tier-M criterion. When in doubt, Tier-S.

Mandatory escape hatch: an implementer working under Tier-M who hits unexpected complexity must upgrade to Tier-S immediately and say so. Forcing a complicated change through the micro tier is a protocol violation worse than over-verifying.

Diff size is not the criterion — judgment surface is. Real anti-pattern: adding `relative_files = true` to coverage config is a one-line diff, but correctness requires `[paths]` mapping analysis and interacts with coverage-floor extraction — small diff, Tier-S judgment surface. Conversely, a 200-line test-only change with a deterministic proof can be honest Tier-M.

The controller assigns the tier at lane dispatch and records the criteria evaluation explicitly: which of 1/2/3 passed and why. The orchestrator may veto or upgrade the tier at any point. Upgrading is never wrong; downgrading mid-flight is forbidden — once a lane is running at a tier, it finishes at that tier or upgrades, never downgrades.

## 4. Gate protocol

Default **owner-direct**: the owner opens the workspace in the Paseo UI and decides with the agent directly. The agent must still report the sign-off list + dispositions to the coordinator control plane (notifyOnFinish carries it). The coordinator records stage/evidence but does not relay a decision it cannot see.

**Relay mode** (`--gate relay` or when the owner asks): the coordinator control plane relays owner decisions only after they exist outside coordinator memory. A relayable decision record contains the plan slug, gate identifier, gate evidence key it decides, item identifiers, per-item verdicts, owner source, and decision time. In manual mode the owner's in-session answer may be transcribed into the coordination record as that durable source. In automation mode the orchestrator consumes its declared owner-decision input; this skill does not define that machinery. Send the verdicts via `send_agent_prompt { agentId, prompt, notifyOnFinish: true }`, preserving per-item wording verbatim.

Rules for both modes:

- Gates are **recurring** — a plan may gate phase-03 and phase-05; treat each as a checkpoint, not a one-shot.
- Verdicts can be **mixed** — approve items 1–8, amend 9, reject 10. Relay per-item verdicts verbatim.
- Dispositions + owner decisions must be **written into the plan/phase files** — durable state, not chat history.
- Batch review: when several plans are gated, the coordinator control plane may present a consolidated pending-gates board for one review session.
- Relaying a gate decision is normally INFO when the agent is stopped or idle at its gate. If the decision changes active work, classify it REDIRECT or CRITICAL under the message-passing protocol before sending; never let the word “gate” excuse the wrong delivery mode.
- Hard adversarial items may optionally route to `paseo-committee` for a recommendation before the owner decides — only when the owner asks.
- No timeout action on a waiting gate — the agent idles safely; the board shows `awaiting-owner`. Silence, absence of a decision record, or an orchestrator cycle boundary is never consent.

### Message-passing classification protocol

Some providers cannot steer: steer degrades to queue, so every non-interrupt message waits for the recipient's turn to end. Cook and verifier turns can run an hour or more. A redirect sent in queue mode is semantically broken — by the time it lands, the work it meant to stop is done.

Classify every controller→subagent message before sending into exactly one class:

- **INFO** — status, added context, non-urgent guidance → queue/steer is correct.
- **REDIRECT** — change of approach, new constraints, stop the current line of work → MUST use `activeTurnBehavior: "interrupt"`. Forbidden from queue, no exceptions.
- **CRITICAL** — wrong branch, wrong file ownership, destructive risk, security exposure → interrupt immediately, no deliberation.

Invariant: any message whose meaning includes "stop or change what you are currently doing" is forbidden from queue mode.

The mode parameter is the enforcement mechanism — Paseo acts on it. Class tags in message content, such as `[INFO]`, `[REDIRECT]` and `[CRITICAL]`, exist only for human audit readability. A tagged-but-queued redirect is a protocol violation. Compliance is measured by the actual `activeTurnBehavior` used; the controller must be able to cite it per message when audited.

Interrupt cost is controlled by commit hygiene, not by avoiding necessary interrupts. Work product lives in filesystem/git, not turn context. Every cook/verifier mandate must include commit-early-commit-often boilerplate at spawn time: each completed sub-step is a commit. Then interrupts cost only in-turn reasoning, never real work. Squash-merge at ship time keeps final history clean regardless. Do not retrofit hygiene mandates into mid-flight agents; apply them at spawn time.

Interrupt semantics are safe to exploit: an interrupt carries earlier agent-queued messages forward in order, so redirecting does not lose accumulated queued context. Human-queued items are the exception — do not rely on them surviving.

Do not interrupt everything. Interrupts have real cost because they cut a turn. This discipline exists precisely so interrupt stays cheap-but-rare. If everything is urgent, nothing is.

## 5. While cooking

- **Permission requests** surface via notifyOnFinish → relay to the owner; don't resolve them yourself.
- **Force-operations are escalation alarms, always**: any permission request or agent action involving force-adding gitignored paths (`git add -f`), `--no-verify`, force-push, history rewrite, or deletion outside the agent's own worktree requires explicit owner sign-off with the reason stated — never a routine coordinator approval, regardless of any coordinator-approval policy or launch-matrix grant in force. Force flags exist to override deliberate repo intent; needing one is prima facie evidence of fighting the repository, and the correct response is to surface it, not to facilitate it. (Pilot-811 lesson: force-added gitignored `plans/` artifacts slipped five review layers because every layer treated the `-f` as routine.)
- **BLOCKED / NEEDS_CONTEXT** → change context, scope, or approach. Never re-send the same prompt (mirrors AGENTS.md orchestration rules).
- **Deviations are expected**: pre-flight file greps undercount blast radius (same-package callers don't match). Compile-required extra files are legitimate; the report must list them.
- **Premise failure**: a plan built on wrong assumptions (e.g. items turn out dead) → agent re-scopes minimal + reports; coordinator escalates big premise breaks to the owner (possibly a red-team round 2).
- **Plan amended mid-flight**: plan files are shared mutable state. If the owner edits `plans/` in the source checkout, sync the changed files INTO the worktree (reverse direction) and prompt the agent to re-read — otherwise it cooks a stale plan.
- **Fences are soft**: "do not push" in a prompt can be exceeded. The real boundaries are the `--ship` flag, the profile choice, and owner-only merge.

## 6. Ship & merge

- **Roles**: the **cook agent** owns the PR — push, PR body (citing the verifier report), CI babysitting, review feedback, rebases. The **verifier** is flag-only — its job ends at verdict + report file. The **coordinator** gates the ship trigger: it relays the verifier's PASS to the cook agent before any push happens. The **owner** merges — always.
- Ship levels: `commits-only` (default) → `draft PR` → `PR + babysit to green`. `--ship` authorizes the top level; even then, the cook pushes only after the coordinator relays a PASS/PASS_WITH_CONCERNS verdict.
- When a plan's PR merges while a sibling's PR is open on a hotspot file: notify the affected cook agent — `send_agent_prompt` "origin/main moved: rebase your branch, resolve conflicts preserving your intent, re-run affected checks." The cook agent owns its own rebase (it has the context).
- Reviewer asks for structural change contradicting the plan → escalate to the owner; evidence-backed rebuttals are the agent's job.

### Classification-based merge gate — degraded CI

Use this gate only when the repo's CI cannot go green for reasons outside the lane's control: account-level Actions outages, billing or spending-limit job-cannot-start failures, or dead workflows. In that state the green-based merge gate is impossible by construction, so the gate shifts from green-based to classification-based. This is a per-repo, per-era posture, typically pre-production — never the fleet-wide default. It lapses as soon as green CI is reliably achievable again or the project ships to production.

Every non-green or missing check on the exact head must be causally classified with inspectable evidence into exactly one class:

- **INFRASTRUCTURE NOISE** — disclose prominently in the merge-ready report; non-blocking.
- **LANE-CAUSED PRODUCT SIGNAL** — hard blocker until fixed and re-verified. No exceptions ever.

There is no third class. **Unknown is not a classification** — it is unfinished investigation.

Burden of proof:

- Prefer positive proof wherever obtainable. Inference from absence-of-local-reproduction is the weakest acceptable evidence and must be disclosed as such.
- **Timing physics**: compare status-posting timestamps against push time. If the pytest suite needs 694s but the failure posted 5min17s after push, workers provably never ran — positive proof of pre-worker failure, not inference.
- **Simultaneity**: statuses posted one second apart with no prior pending statuses indicate a synthetic reporting path, such as pre-worker failure loops, not real lane execution.
- **Flake reproduction stats**: repeated single-test runs on the exact head AND base — for example 10/10 head and 5/5 base passing — can prove non-determinism or lane-independence.
- **Cache-artifact forensics**: coverage or build artifacts restored from remote cache can carry non-portable absolute paths. Check whether the failure is an artifact-contract failure rather than product behavior.
- **Zero-overlap reasoning**: when a merge refresh brings in files with provably zero intersection with lane files and the first parent is the exact previously verified head, full re-verification is unnecessary; light validation plus merge-cleanliness proof suffices. State this reasoning explicitly in the report.

The trust basis stays strict: verifier PASS or PASS_WITH_CONCERNS backed by local validation evidence is primary. External live checks such as CodeRabbit or advisory AI review still require full disposition — zero unaddressed substantive feedback. The classification gate never relaxes either requirement.

Before merge-ready, every verifier concern, every confirmed flaky or pre-existing defect, and every residual uncertainty — including "exact failing step unknown" — must exist as a filed GitHub issue with evidence and a suggested direction. The merge-ready report must list exact issue URLs. A "zero concerns filed" claim requires explicit justification.

The merge gate authority — orchestrator or owner — independently re-verifies every classification instead of trusting fleet assertions. Evidence must be inspectable: linked logs, timestamps, and reproduction stats, not claims. Disclose external review coverage limitations honestly; for example, "advisory review produced zero usable findings" means verification rests on the independent verifier alone.

### Babysit loop — cook-owned via `pr-review-loop`

1. The cook agent babysits its own PR in-turn via `pr-review-loop`, resolved through the runtime skill catalog; `pr-review-respond` must be available in the same runtime. The coordinator verifies both before authorizing ship. Each round is `sleep` + its snapshot script — evaluate → fix → commit → push → reply until checks are green on the current head and no pending feedback. Default knobs; `--baseline=now` only if the owner wants pre-open feedback ignored.
2. The loop's standing authorization covers per-round fix+push+reply — no per-comment re-approval. Its escalation list becomes coordinator dispatches: LOCKED findings, product/scope calls, merge conflicts, auth failures, unrelated CI red → loop exits **BLOCKED** with evidence.
3. On `notifyOnFinish`, read the completion report: **DONE** → `ready-for-merge` → report to owner. **BLOCKED / max-rounds idle** → `needs-owner` or re-dispatch with changed scope — never resend the same "babysit" prompt.
4. **Sibling merge on a hotspot is still coordinator work** — the loop only watches its own PR's head. Dispatch the rebase notice above via `send_agent_prompt`; it interleaves with the running loop.
5. Commits-only plans skip this stage — no PR, no loop.
6. The loop already encodes the hard rules: never merge, approve, resolve conversations, or force-push.

## 7. Dependency scheduling

- **blockedBy** → do not spawn until the blocker's merge commit lands on `origin/main`; then branch off fresh main. Read-only phases of a blocked plan (inventory, baseline capture) may run early only if they don't need the blocker's code — ask the owner first.
- **Stacked branches** (plan B off plan A's unmerged branch): only on explicit owner request — merge-order coupling is fragile.
- **Partial fleet failure**: if a plan fails verification or is abandoned, halt its dependents; independent siblings continue.

## 8. Close-out (per plan, in this order)

1. **Verify merge yourself**: `git fetch origin main && git log origin/main --oneline` — find the merge/squash commit. Don't trust agent claims.
2. **Sync durable state**: archiving the workspace runs the teardown script which rsyncs `plans/` + `docs/superpowers/` back to the source checkout. For an earlier sync, run the project's `sync-plans` script from `paseo.json` (or rsync the plan dir back manually). `plans/` is gitignored — unsynced status updates die in the worktree.
3. **Archive the workspace** only after merge verification — an archived unmerged worktree forces a `checkout-branch` recovery. **Remote workspaces**: `archive_workspace` has no `serverId` — cleanup runs through a utility agent on the owning host (see Multi-host execution), including merged-branch deletion in the remote checkout.
4. **Aggregate follow-ups**: collect all agents' production-watch/runbook/doc-debt items into one fleet follow-up list for the owner.
5. Update the fleet board.

Concurrent teardowns are safe: the sync uses rsync `-u` (mtime) so a stale copy in worktree A can't overwrite worktree B's newer plan files in the source.

## 9. Rejoin / recovery (coordinator session replaced)

Fleet truth lives outside the coordinator. A new session rebuilds the board:

1. `paseo workspace ls` → live `cook:` workspaces + worktree paths.
2. `list_agents` → filter client-side by `labels.fleet == "<program>"` or by workspaceId → agent status.
3. Per worktree: `git log origin/main..HEAD --oneline` + `git status` → commits, cleanliness.
4. `gh pr list --state open` → open PRs + check status.
5. Plan `status:` frontmatter + phase checkboxes → ground truth of progress.
6. Resume: `send_agent_prompt` to live agents. Dead agent + live branch → `create_workspace { isolation: "worktree", mode: "checkout-branch", branch }` + fresh agent briefed "resume from current state; plan files are the source of truth."

## 10. Gotchas (hard-won)

- **Never copy `plans/` into a worktree by hand** — the setup script owns it; a bulk `cp` can race it, and one stray `rm` destroys other plans' context. Top up single missing dirs only.
- **Double-check before creating a workspace** — an existing workspace/branch for the slug means resume, not duplicate.
- **A quiet agent is not a stalled agent** — check `get_agent_status`/`get_agent_activity` before intervening.
- **`prek`/git hooks break in worktrees** (generated scripts can point at deleted paths) → regenerate hooks from the main checkout. If they still cannot run, stop or escalate with evidence; `--no-verify` is allowed only with explicit owner approval for that commit plus manual-suite evidence.
- **Worktrees lack secrets** (env profiles, seeds envs are gitignored) — external-env work is parked with the owner, period.
- **Instructions are soft, flags are hard** — don't rely on prompt fences for irreversible actions; use profile choice + `--ship` + owner-only merge.
- **Keep plan-file writes scoped to the plan's own slug** — agents editing other plans' files corrupts the sync-back.
- **Cost**: parallel max-thinking agents + full monorepo suites are expensive — use the cap, and downgrade profiles for mechanical plans.

## Fleet board

Maintain and show on every fleet update:

`plan | workspace | agent | branch | stage: forge|redteam|preflight|cooking|gated|verifying|pr-open|merged | pending items`
