# 07-goss: prove the hardening worked

## What this folder is for

Hardening without checking is a guess. **Goss** runs hundreds of small tests on a VM ("is `/tmp` mounted `noexec`?", "is root SSH login off?") and writes a **JSON report** a machine can read. The tests come from the Ansible Lockdown **RHEL10-CIS-Audit** pack, which matches the CIS rule numbers used by the hardening role.

`audit.yml` in `06-ansible` drives this folder; you rarely run the script directly.

## Key files

| File | What it does |
|---|---|
| `run_goss.sh` | Runs Goss with the audit pack on the VM. Passes about 11 facts (OS, benchmark level, etc.) as `--vars-inline`, the same way the upstream `run_audit.sh` does. Writes `/opt/goss_<hostname>.json` |

Two environment variables control it:

| Variable | Pipeline value | Meaning |
|---|---|---|
| `HEAVY` | `false` | `run_heavy_tests`: the slow tests that scan the whole filesystem |
| `CONCURRENCY` | `2` | How many tests run at the same time |

## Versions and why these ones

- **Goss 0.4.10** (release tar.gz; needs `tar` on the VM).
- **RHEL10-CIS-Audit, branch `benchmark_1.0.1`, pinned to one commit.** Lockdown 1.2.0's built-in audit and the newest audit pack have moved to a different tool, so this older branch is the last one that works with plain Goss. Pinning the commit means the test set does not change under us.

## Reading the result

```bash
jq '.summary' reports/goss_vm-a.json
# test-count, failed-count, total-duration
```

Score = (tests − failed) ÷ tests. `audit.yml` fails the pipeline under **90%**. Green run v0.4: **96.5% on both VMs**. Every remaining failure should either be fixed through `group_vars` or explained as an exception.

## Errors we hit

| Symptom | Cause | Fix |
|---|---|---|
| Goss killed, exit code 137 | Out of memory: 50 tests in parallel on a 2 GB VM | `CONCURRENCY` lowered to 2-4 |
| Still out of memory on vm-b | Goss holds the output of heavy tests in RAM (not auditd, not tmpfs) | `HEAVY=false`. With heavy tests on, vm-a scored 94.6%; note this as a limit |
| Copying the audit pack very slow | `copy` module sends files one by one | Pack it as a tar and use `unarchive` |
| "dubious ownership" Git error in Jenkins | Audit temp dir created by your user, then used by `jenkins` | Per-user temp dir `/tmp/rhel10-audit-<user>` |
| `scp` of report: permission denied | Report owned by root | `chmod 0644` it first, or fetch it with Ansible using `become` |
