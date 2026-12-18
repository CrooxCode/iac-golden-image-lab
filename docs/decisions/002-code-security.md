# 002: Code security (secrets and insecure IaC)

**Status:** Accepted, 2026-12-18
**Requirement:** Open requirement 2, Code security

## Problem

Two risks:

1. **Hardcoded secrets.** An SSH private key, sudo password or password hash committed to Git stays in history forever, even after the file is deleted. Anyone with repo access (or a leaked clone) gets access to the VMs.
2. **Insecure infrastructure-as-code settings.** For example an Ansible task that disables certificate checks, or Terraform that exposes something it should not.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| **gitleaks** (chosen for secrets) | Single static binary, fast, scans full Git history, JSON report, has a pre-commit mode | Regex/entropy based, can miss custom secret formats |
| TruffleHog | Can verify if a found secret is live | Bigger, verification calls external services, more than needed here |
| **Checkov** (chosen for IaC) | Free, one tool for Ansible and Terraform (and Dockerfiles, K8s), JSON output | Python install with many dependencies |
| tfsec / Trivy config | Good Terraform rules | Only Terraform rules are useful to us; nothing for Ansible; no libvirt rules either |
| KICS | Broad coverage | Usually run as a container; heavier on an 8 GB laptop |

## Choice

- **gitleaks v8.30.1**
  - Jenkins: scans the **whole Git history** and writes a JSON report to `reports/`. First full scan: 24 commits, no leaks.
  - pre-commit hook: scans **staged changes** before every commit, so a secret never enters history in the first place.
- **Checkov 3.4.15** on `06-ansible/` and `04-terraform/`, JSON report archived in Jenkins.
  - Ansible: 6 passed, 0 failed.
  - Terraform: 3 files scanned, but Checkov has **no rules for the libvirt provider**, so it reports nothing useful. See Limits.
- Checkov is installed in its **own virtual environment** (on the laptop `~/.venvs/checkov`, in Jenkins inside `/opt/ci-venv`). Installing it with `pip --user` upgraded shared Python packages and broke `virtualenv` / `pre-commit`. Isolating it fixed that.

How secrets are actually kept out of the repo (the part the scanners check):

- SSH key, sudo password and the cloud-init password hash live in **Jenkins credentials** (`vm-ssh-key`, `ansible-become-pass`, `tf-ansible-pw-hash`) and reach Terraform as `TF_VAR_*` environment variables.
- Terraform state (which can contain those values) is stored **outside the repo and workspace** at `/var/lib/terraform-state/lab`.
- `.gitignore` excludes `*.tfstate`, `.terraform/`, images, logs and `reports/`.

## Limits

- gitleaks finds secrets that look like secrets. A password like `Summer2026` in a variable called `x` can slip through.
- Checkov has no libvirt rules, so Terraform security here relies on the mitigations above and on code review, not on a scanner.
- Neither tool checks the running VMs; that is the job of Lockdown and Goss.
- A secret already pushed must be **rotated**, not just deleted. The scanner only tells you it happened.

## Placement

- **pre-commit (gitleaks staged):** stops the secret before it is committed. This is the only point where it is still cheap.
- **Jenkins Security stage, right after Lint:** full-history gitleaks plus Checkov. Early, because a leaked secret or an insecure setting should stop the pipeline before it builds or deploys anything with it.

## Gate

- **Fails the build:** any gitleaks finding; any failed Checkov check.
- **Only warns:** Checkov "skipped" checks are listed in the report but do not fail.

## Exceptions

- False positive in gitleaks: add the fingerprint to `.gitleaksignore` with a comment.
- Checkov: skip one check inline (`#checkov:skip=CKV_XXX: reason`) so the reason sits next to the code.
- Both are reviewed in the pull request. In a real organisation the **security team** signs off on any skipped security check, and a real leaked secret triggers rotation by the system owner.
