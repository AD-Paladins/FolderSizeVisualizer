# CI Standard

This document is the source of truth for what the CI runs, why, and what is
deliberately not there. It was established 2026-12-13 against current GitHub
Actions standards (GitHub Docs *Secure use*, OWASP Actions cheat sheet,
actions/runner-images readmes) and verified by green runs on PR #28.

## Workflow

Single workflow: `.github/workflows/swift.yml` ("Test"), triggered on push and
pull request against `main`.

### Guardrails (all jobs)

- `permissions: contents: read` — least privilege for `GITHUB_TOKEN`.
- `concurrency` per ref with `cancel-in-progress: true` — superseded runs die.
- `timeout-minutes` on every job — no hung runners.
- Third-party actions pinned to commit SHAs (checkout v7.0.1, cache v6.1.0);
  `.github/dependabot.yml` (ecosystem `github-actions`, weekly) keeps pins
  current. Dependabot does not track runner image labels; bump those by hand
  when a new major image goes GA.

### Jobs

| Job | Runner | What it verifies |
| --- | --- | --- |
| Build | `xcode-27` (macOS 27 + Xcode 27.2) | The app compiles on the latest stable toolchain |
| Lint | `macos-26` | Ratchet gate: lines added or changed vs the base ref must be swift-format clean (`scripts/lint-changed.sh`) |
| Docs lint | `macos-26` | Blocking gate: `docs/**/*.md` must be markdownlint-clean with `.markdownlint.jsonc` |
| Test (macos-26) | `macos-26` (Xcode 26.6 default) | Tests pass on the previous Xcode major |
| Test (xcode-27) | `xcode-27` (Xcode 27.2) | Tests pass on the latest Xcode |

Runner policy: pin the latest **stable major** images; never the floating
`macos-latest` (it drifts when GitHub moves the label). Images pair one Xcode
major with its matching OS: running Xcode 26.3 on a macOS 15 runner crashes
`actool` with `IBPlatformToolFailureException`, so Xcode version and OS must
move together via image choice, not `xcode-select` on an older image.

Caching: DerivedData cached per image label in the cache key — DerivedData is
toolchain-specific; a cache built by one Xcode must never be restored by
another. No `clean` step (counterproductive with cache).

### Lint ratchet

The repo carries ~6.7k pre-existing swift-format violations (45 files), so a
whole-repo blocking gate would fail on day one and a whole-repo reformat is a
multi-thousand-line diff. The Lint job therefore gates only added or changed
lines against the base ref. A full reformat, if ever wanted, is its own
explicit decision.

### Docs lint

`markdownlint-cli2` over `docs/**/*.md`, blocking (the tree was brought to
zero violations before the gate landed, so it is green on day one). Config:
`.markdownlint.jsonc` — MD013 (line-length) off because knowledge docs use
long lines by design; MD060 (table-column-style) left at its default `any`,
which flags internally inconsistent tables without imposing a house table
style. `markdownlint --fix` normalized mechanical drift (blank lines, fence
pairing); language tags on fenced blocks and the few structural one-offs were
fixed by hand.

## Release workflow

`.github/workflows/release.yml` is tag-driven: pushing a tag matching `v*`
builds the app from the tagged commit on `macos-26`, zips it with
`ditto -c -k --keepParent`, and publishes a GitHub Release whose notes are
GitHub's auto-generated "What's Changed" with a custom installation preamble
prepended. A `workflow_dispatch` run builds the same zip and uploads it as a
workflow artifact **without publishing**, so the pipeline can be dry-run
against `main` before cutting a real tag.

Guards:

- The tag version must equal `MARKETING_VERSION` in the pbxproj; the job fails
  loudly on mismatch instead of publishing the wrong build.
- `permissions: contents: write` scoped to this workflow (no personal token);
  `concurrency` keyed on the ref with `cancel-in-progress: false` so a tag is
  never built twice concurrently.
- Both actions are SHA-pinned per the repo convention
  (`actions/checkout` v7.0.1, `actions/upload-artifact` v7.0.2).

Builds are **unsigned** on purpose: the project has no Apple Developer
license, so zips ship unsigned and Gatekeeper asks for right-click → Open on
first launch. When a Developer ID certificate exists, add `codesign` +
`xcrun notarytool` steps and the repository secrets (base64 `.p12`, its
password, App Store Connect API key) and flip `CODE_SIGNING_ALLOWED`;
nothing else changes. Release versioning stays manual: a normal commit bumps
`MARKETING_VERSION`, then the tag is pushed (first automated release candidate
after this workflow: `v1.1.2` or the next version cut).

## Deliberately absent (with reasons)

- **CodeQL**: does not support Swift, and the repo has no other supported
  language (the landing page has zero `<script>` tags). It would scan nothing.
- **dependency-review**: no dependency manifests exist (no Package.swift,
  package.json, Podfile). Revisit when one appears; the supply-chain
  guardrails here are pinned action SHAs + Dependabot.
- **Code coverage**: `-enableCodeCoverage` was removed; it had no consumer.
- **UI tests in CI**: the `FolderSizeVisualizerUITests` target has no shared
  scheme and is not wired into CI (operator decision; unstable on hosted
  runners). Runnable locally.
- **Merge queue, CODEOWNERS, layered PR/merge gates**: solo-maintainer repo;
  they add ceremony without contention to manage.
- **Warnings-as-errors**: ENABLED for both the app target and the test target
  via `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` in their build configurations
  (`project.pbxproj`, Debug and Release each). The 21 redundant `await`s
  (`UnnecessaryEffectMarker`) across the four detector files under
  `FolderSizeVisualizer/Services/ArtifactDetectors/Detectors/` were removed
  in the cleanup PR; the test-target diagnostics were refactored in the
  follow-up PR: `Thread.sleep` in async contexts replaced by
  `Task.sleep`, a key path to a MainActor-isolated property moved behind
  `@MainActor` on the test, one `var` that was never mutated became `let`,
  and one redundant `await` on `Data.write` removed. Both targets now
  compile with zero warnings under the flag. A gate that is red on day one
  is theater.

## Branch protection and repo settings

`main` protection (applied 2026-12-13, `Docs lint` added 2026-12-13): required
status checks `Build`, `Lint`, `Docs lint`, `Test (macos-26)`,
`Test (xcode-27)`; required conversation
resolution; force-push and deletions disabled; `enforce_admins` off as the
maintainer escape hatch. `delete_branch_on_merge` enabled.

Repo security baseline for a public repository (GitHub Docs minimum): secret
scanning and push protection enabled; **Dependency graph and Dependabot
alerts still need the UI toggle** (Settings → Code security and analysis) —
there is no REST endpoint to enable them for public repos. Without the
dependency graph, Dependabot cannot see vulnerabilities; today the repo has
no dependency manifests, so nothing is missed yet.
