# 001: Code quality (linting and pre-commit)

**Status:** Accepted, 2026-12-18
**Requirement:** Open requirement 1, Code quality

## Problem

Broken YAML, a bad Ansible task or a badly formatted Terraform/Packer file is cheap to fix on my laptop and expensive to find 15 minutes into a Packer build. Without a lint step, mistakes reach the expensive stages and the pipeline fails late, or worse, it passes with sloppy code that nobody can review.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| **pre-commit framework with one hook per linter** (chosen) | One config file (`.pre-commit-config.yaml`), same checks on my laptop and in Jenkins, free, runs only on changed files locally | Extra tool to install; hooks must be kept up to date |
| Separate `sh` steps in the Jenkinsfile only | Simple, nothing to install on the laptop | Errors are found only after a push; laptop and CI can drift apart |
| MegaLinter (Docker image with many linters) | Very broad coverage in one tool | Large container image, needs Docker/Podman, heavy for an 8 GB laptop, many linters I would not use or be able to explain |

## Choice

`pre-commit` with these hooks:

- `pre-commit-hooks` v5.0.0: trailing whitespace, end-of-file, check-yaml, large files, merge conflicts
- `yamllint` (local hook, config in `.yamllint`; ignores the downloaded `roles/rhel10cis`, `06-ansible/.ansible/` and `.terraform/`)
- `ansible-lint` (local hook, runs in `06-ansible/`, `profile: production`, `offline: true`, excludes `roles/rhel10cis` because we must not edit the upstream role)
- `terraform fmt -check -recursive`
- `packer fmt -check`
- `gitleaks` (secret scan of staged changes, see decision 002)

Why: one tool, one config, and the **same command** (`pre-commit run --all-files`) runs on my laptop and in the Jenkins **Lint** stage. "It passed on my machine" means it passes in Jenkins.

`offline: true` stops ansible-lint from trying to download collections at runtime, so the lint result does not depend on the network or on Galaxy being up.

## Limits

- Linters check style and known bad patterns, not whether the code does the right thing. A valid Terraform file can still create the wrong VM.
- `terraform fmt` and `packer fmt` only check formatting. `terraform validate` and `packer validate` catch more and are a possible next step.
- The upstream Lockdown role is excluded, so problems inside it are not reported (we pin a release tag and trust upstream instead).
- A developer can skip local hooks with `git commit --no-verify`. That is why Jenkins runs the same checks again.

## Placement

1. **Locally, on every `git commit`** (pre-commit hook): fastest feedback, seconds not minutes.
2. **Jenkins Lint stage, first stage after checkout:** the enforcement point, because local hooks can be skipped. It runs before Packer, Terraform or Ansible so a typo never costs a 9-minute image build.

## Gate

- **Fails the build:** any hook returning non-zero (any yamllint error, any ansible-lint violation in the production profile, any file needing `fmt`, any secret found).
- **Only warns:** yamllint `warning` level rules (for example line length) are shown in the log but do not fail.

## Exceptions

- A single ansible-lint finding can be skipped with `# noqa: <rule>` on that line, plus a comment saying why. Whole rules can only be skipped in `06-ansible/.ansible-lint` (`skip_list`), which is reviewed in the pull request.
- In a real organisation, adding to `skip_list` or excluding paths would need approval from a second engineer (code review) and, for rules with security impact, the team lead.
