---
name: pr-judgment-day
description: "Trigger: juzgá el PR #N, revisa el PR #N, review PR #N, judgment day PR, judge the PR, PR review with judges, dual blind PR review, juzgar el PR, adversarial PR review. Run the Judgment Day blind dual review over one open PR diff and report the ledger."
license: Apache-2.0
metadata:
  author: "andres"
  version: "1.0"
---

# PR Judgment Day

## Activation Contract

Load when the user explicitly asks for Judgment Day, dual review, or adversarial review **of a pull request** in this repo. Resolve exactly one PR number before starting. Do not start for ordinary reviews, RDD native reviews, or merges — Judgment Day is independent and never authorizes delivery.

## Hard Rules

- One PR per run; never batch.
- Follow the `gentle-ai-judgment-day` skill transaction rules: two blind judges, zero refuters, at most two rounds, survivors of round two escalate.
- Judges are read-only subagents (`jd-judge-a`, `jd-judge-b`); fixes only via one `jd-fix-agent` dispatch on controller-authorized IDs.
- Never treat judge output as merge authority; it is review evidence only.

## Decision Gates

| Need | Action |
| --- | --- |
| Review one PR with blind judges | This skill |
| Native RDD review of a candidate | `gentle_review` lifecycle (separate) |
| Single-lens quick check | `review-risk` / `review-reliability` / `review-resilience` / `review-readability` subagents |
| >400 changed lines or hot path | Full 4R sweep budget (two sweeps per judge) |

## Execution Steps

1. Resolve the PR: `gh pr view <N> --repo AD-Paladins/FolderSizeVisualizer --json number,title,headRefName,baseRefName,state`. Abort if not OPEN.
2. Fetch and snapshot the committed diff: `git fetch origin && git diff origin/<base>...origin/<head>` plus `--stat`. Bind this as the initial review tree; never review the live worktree.
3. Collect repo context for the judge prompts: the feature's authoritative spec under `docs/knowledge/specs/` (read `depends-on.md` first), and the repo rules below.
4. Launch `jd-judge-a` and `jd-judge-b` concurrently with identical criteria: the frozen diff, the spec paths, and the repo rules. Each returns candidate rows only (severity BLOCKER|CRITICAL|WARNING|SUGGESTION, evidence class, causal disposition, proof refs).
5. Freeze and canonicalize rows (`JD-A-NNN` / `JD-B-NNN`). WARNING/SUGGESTION are informational, never scheduled for fixes.
6. Severe survivors: ask the human before any fix batch; dispatch `jd-fix-agent` once on the authorized IDs; re-judge only those IDs against the fix diff; one more round max; then escalate.
7. Report: target, frozen ledger, rounds used, terminal `JUDGMENT: APPROVED | ESCALATED`. Offer to post the ledger as a PR comment (drafted with `comment-writer`, in the PR thread language) — posting is a separate human decision.

## Repo Rules (inject into both judges)

- App target is MainActor-isolated (`--default-isolation=MainActor`); pure helpers called from nonisolated contexts must be `nonisolated` (Swift 6 strict concurrency).
- User-facing UI strings are English plain literals; no `NSLocalizedString`/`Localizable.xcstrings` keys. Flag any Spanish user-facing string in simulator/artifact UI.
- SPEC files under `docs/knowledge/specs/` are authoritative; code must match them. Flag behavior that contradicts the spec.
- Simulator deletion goes only through `xcrun simctl` via `FileSystemHelper.runProcess`; flag any `rm -rf`/FileManager delete of simulator data.
- Tests run via `xcodebuild test -project FolderSizeVisualizer.xcodeproj -scheme FolderSizeVisualizerTests -destination 'platform=macOS'`; flag untested behavior changes.

## Output Contract

Return: PR number/title, frozen finding IDs with severities, fix rounds used, final verification evidence, and the terminal judgment. Never claim judge output authorizes merge, push, or PR actions.