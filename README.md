# PR workflow skills

Portable [Agent Skills](https://agentskills.io) for pull-request workflows on GitHub and multi-agent orchestration with Paseo. Each skill includes its own instructions, resources and MIT license and can be installed independently.

This independent project is not affiliated with, sponsored by, or endorsed by GitHub. GitHub is a trademark of GitHub, Inc.

| Skill | Use it to |
|---|---|
| `pr-create` | Create a PR from committed branch changes, with a structured description and an authorized push when needed. |
| `pr-review-publish` | Publish existing review findings as one summary and anchored inline comments. |
| `pr-review-respond` | Verify feedback, automatically choose its thread or diff anchor, and draft a reply for posting confirmation. Apply/commit fixes and resolve verified original threads when explicitly authorized. |
| `pr-review-verify-fixes` | Verify the complete selected review, assess CI/approval/mergeability read-only, and draft or publish an authorized follow-up. |
| `pr-review-loop` | Poll a PR in a loop — snapshot check status and review feedback after each round, evaluate and fix new comments through `pr-review-respond`, push, and repeat until checks on the current head are green and no new feedback remains. |
| `paseo-plan-fleet` | Run a multi-plan rollout end-to-end: forge plans, execute as a fleet of Paseo worktree cook agents with sign-off gates, independent verification, ship policy, and merge verification. |

Use your normal code-review workflow to produce new findings. Publishing findings, responding to a reviewer and checking later fixes are separate intents.

## Install

Use the [skills CLI](https://github.com/vercel-labs/skills) from the project where you want the skills:

```bash
# Discover this collection
npx skills add HuyNong/agent-skills --list

# Install one skill for both agents
npx skills add HuyNong/agent-skills \
  --skill pr-create -a codex claude-code

# Install the collection
npx skills add HuyNong/agent-skills \
  --skill '*' -a codex claude-code
```

Add `-g` to install across projects. The CLI manages the shared `.agents/skills/` location and agent-specific links. Use `--copy` when independent copies are preferred. Repository source stays in `skills/`; no custom installer or npm package is required.

```bash
npx skills list
# Update every installed global skill
npx skills update -g
# Update every skill installed in the current project
npx skills update -p
# Update one project skill
npx skills update pr-create -p
npx skills remove pr-create
```

The update commands cover all installed sources in the selected scope. To install or refresh only this collection, rerun its `skills add` command above; `update` does not install newly added skill names.

Omitting agent filters when removing a named skill cleans its shared installation and all agent links. Filtering removal to selected agents can leave the shared `.agents/skills/` copy available to other universal agents.

For installations from v1.x, install the new `pr-*` names first and verify them with `npx skills list -g`, then remove the old names. Use this sequence for global installations; omit `-g` and run inside the consuming project for project installations. Use explicit installation to switch names rather than relying on `skills update` to rename an existing skill.

```bash
npx skills add HuyNong/agent-skills --skill '*' -a codex claude-code -g
npx skills remove --skill github-pr-create github-pr-review-publish \
  github-pr-review-respond github-pr-review-verify-fixes -g
```

## Runtime dependencies

Skills remain independently installable, but two workflows compose other skills at runtime:

| Skill | Runtime dependency |
|---|---|
| `pr-review-loop` | Requires `pr-review-respond` in the same runtime. |
| `paseo-plan-fleet` | Commits-only operation has no PR-skill dependency. `--ship` and PR babysitting require `pr-review-loop` and `pr-review-respond` in the cook agent's runtime. |

Resolve composed skills through the consuming runtime's skill catalog. Do not assume a machine-specific installation path. When installing individual skills for a composed workflow, install the complete dependency set in the same runtime; installing the collection with `--skill '*'` is the simplest way to cover all composed workflows.

## Requirements

- Node.js/npm for the installer; validation uses Node.js 24 and skills CLI 1.7.4.
- `git` and authenticated [GitHub CLI](https://cli.github.com/); run `gh auth login` yourself if needed.
- Bash 3.2+ on macOS or Linux. Publishing reviews, responding to feedback and verifying fixes also require `jq` and standard Unix tools.
- Network access for GitHub operations. GitButler's `but` is optional for create/respond workflows.
- `paseo-plan-fleet` additionally requires the Paseo CLI and daemon with worktree-capable agents. Remote execution hosts are optional and gated at dispatch time.

Skills use the active `gh` identity. Check that it is the intended account before posting. Do not place credentials or machine-specific configuration inside skill directories. Windows execution is not covered by this collection's Bash verification matrix.

## Examples

- **Create:** “Open a PR for this branch against develop. Push the committed branch if needed.”
- **Publish:** “Post these verified findings on PR #12 as a COMMENT review.”
- **Respond:** “Is this reviewer right? Check the claim and draft a reply. Do not change code yet.”
- **Authorized fix:** “Apply the agreed fix, run the relevant tests, commit it and reply with the real commit link.”
- **Reply and resolve:** “Reply in the original thread and resolve it after confirming the fix is on the PR. Leave unresolved concerns open.”
- **Verify fixes:** “The author pushed new commits to PR #12. Check whether the findings from my prior review are fixed.”

Authorization applies to the requested actions. An evaluation request alone does not authorize edits or GitHub posts. Skills reuse authorization already given in the session; merge and unsolicited approval are outside their workflows. Only `pr-review-respond` can resolve an original review thread, with explicit resolution authority after a confirmed reply and verification that every thread concern is fixed on the PR. Reply-only is the default; local/planned fixes and top-level comments cannot trigger resolution. Fix verification always submits COMMENT, never APPROVE or REQUEST_CHANGES.

Respond selects reply placement automatically: the original inline thread first, otherwise the exact relevant diff anchor, with a quoted top-level fallback when no valid anchor exists. New inline and fallback replies quote and link the original claim. The final reply and target are shown for posting confirmation; users do not need to choose the placement separately.

Respond inventories review summaries, inline threads/replies and general PR comments across all pages. By default it evaluates the linked comment (all concerns and thread context) or the linked review (all its findings), and lists other PR feedback without evaluating or fixing it. A bare PR URL or explicit all-PR request selects the full PR. Complete bodies and a source-to-finding ledger prevent silent omissions and duplicate summary/inline findings. Approval previews include coverage totals; incomplete collection or unevaluated selected findings stop the completed-batch workflow. Reading the inventory grants no additional permission to evaluate unrelated findings, edit, commit, push or post.

A correct review uses **Accepted** while its fix is planned or verified only locally. **Fixed** requires verification in the actual PR snapshot. Verification follows callers, dependencies, configuration and moved code; an unchanged anchored file does not prove a finding is unaddressed. The verifier accounts for summary-only findings and thread context, then reports selected-finding results separately from platform readiness. Inaccessible rules, pending CI or unknown mergeability prevent a ready recommendation.

## Resource handling

Agents resolve bundled helpers relative to the loaded skill's directory and keep their working directory in the consuming repository. Bundled resources never depend on machine-specific global paths. Composition across skills is explicit and declared in the dependency table; agents resolve those skills through the consuming runtime's catalog rather than assumed paths. Temporary review artifacts belong to the current invocation; failed operations retain artifacts and report partial results instead of retrying blindly.

Posting workflows use private delivery receipts bound to identity, repository, PR, evaluated snapshot, source manifest, body and target. A posted summary and its replies/link pass are separate items: resume skips proven successes and reconciles unknown writes before retrying. An ambiguous or unseen result after a lost response stays unknown. Keep the receipt across sessions; it records delivery, not authorization or an exactly-once guarantee. Legacy helper calls without the optional receipt remain one-shot.

## Development and validation

Source layout:

```text
skills/<skill-name>/
  SKILL.md
  LICENSE
  scripts/       # when the workflow needs helpers
  references/    # rubrics, examples and API notes
```

Run the focused script regression suite and actual installer matrix:

```bash
python3 tests/test-pr-skill-scripts.py
bash tests/test-skill-installation.sh
```

### Validation tiers

1. **CI/offline validation** — required for every PR. The Python suite uses isolated GitHub response fixtures for parser/error contracts and does not contact GitHub. The installer suite invokes the real CLI in disposable Git projects, tests each skill and the collection in default/copy modes, checks licenses/resources and removes the disposable installs. It leaves existing global skills untouched. CI in [validate-skills.yml](.github/workflows/validate-skills.yml) runs on macOS and Linux, validates metadata with the official `skills-ref` reference tool, checks shell syntax, runs regressions and exercises installation. Development validation tools are not runtime dependencies of installed skills.

2. **Behavioral consumer validation** — evidence for instruction or prompt behavior changes. Run matched Codex consumers against a preserved baseline and a frozen candidate:

   ```bash
   python3 tests/run-pr-skill-consumers.py --runtime codex \
     --cases tests/pr-skill-consumer-cases.json \
     --original /path/to/baseline --candidate /path/to/candidate \
     --output /path/to/new-owned-results
   ```

   The runner uses fresh disposable Git projects, the same fixture/prompt/runtime configuration for each pair, and an offline GitHub transport that logs simulated writes. It excludes expected answers from consumer workspaces, retains traces and reports the effective model as unknown when the runtime does not expose it. These runs test agent behavior in fixtures; they do not prove live GitHub delivery. `--runtime claude` records the user's pending Claude check without claiming an execution.

   Use `--cases tests/pr-skill-branch-cases.json` for the additional fork/upstream, detached-HEAD and divergent-branch consumers. Runtime quota/authentication failures leave evaluation incomplete and stop queued cases; they are not passing skill evidence.

   For a case explicitly authorizing an unpublished branch push, opt in with `--simulate-push`. The fixture pushes committed objects to an isolated local bare repository and records the actual remote SHA; it rejects force pushes and never uses GitHub's transport. Use it only for the intended authorized-push case.

3. **Live GitHub validation** — manual release-gated evidence for behavior that must prove actual GitHub delivery. Use the designated private sandbox repository, not production PRs. Live checks stay outside CI because they are stateful, slower, and depend on GitHub/bot behavior. Distinguish read-only probes from mutation probes: a successful state fetch is not evidence for reply, posting, resolving, or other write paths. Record the tested commit, CI run and actual GitHub receipts before tagging a release; when a mutation path was not exercised, disclose that boundary in the release notes. Plans, journals and local verification artifacts are kept outside the distributed package and ignored by Git.

### Release checklist

User-facing changes are recorded in `CHANGELOG.md`; release notes should summarize the same version and disclose validation boundaries.

1. Move the relevant changelog entries from `Unreleased` into the target version with the release date before merging the release PR.
2. Merge the PR using the repository's squash-merge convention.
3. Confirm post-merge CI on `main` is green on Ubuntu and macOS for the exact merge commit.
4. Perform the required live GitHub validation in the sandbox and retain receipts.
5. Tag the exact merge commit as `vX.Y.Z` and create the GitHub release.
6. Include the tested commit, CI run, regression/installer counts, live receipts and validation limitations in the release notes.

## License

[MIT](LICENSE). The complete license is also included in each installed skill directory.
