# Explaining your own version

This repo is one cadet's version. Yours will be different, and that is fine: the brief says *"we care more about why you picked something than what you picked"* and *"a simple tool you can defend beats a popular tool you can't explain."*

Use this page to check you can explain **your** pipeline. For each stage, try to answer the questions out loud without looking at your code. If you cannot, that is the part to read again. The answers from this repo are in the folder READMEs and `docs/decisions/`, so you can compare.

## A simple pattern for any choice

When someone asks "why did you do X?", answer in four short parts:

1. **The problem:** what goes wrong without it.
2. **What I picked:** the tool or setting.
3. **What else I looked at,** and why I did not pick it.
4. **What it does not cover** (its limits).

Example: *"Terraform state can be lost if Jenkins wipes the workspace, and then I can't destroy the old VMs. So I keep it in `/var/lib/terraform-state/lab`. A remote backend like S3 would be better for a team, but it isn't free on a laptop. The limit: if the laptop disk dies, the state is gone too."*

---

## Questions per stage

### Golden image (Kickstart + Packer)
- Why build your own image instead of using the AlmaLinux cloud image? *(Hint: the cloud image has no LVM and no CIS partition layout.)*
- Which mount points are separate LVs, and which mount options did you set? Why can Ansible not fix this later?
- Why is the image **unhardened**?
- Where does the version number come from, and where else does it appear?
- Which Kickstart file does Packer actually use?

### Terraform
- What is Terraform state, where is yours, and why there?
- How does a VM get its hostname, SSH key and password? What is cloud-init?
- What does "3 disks" mean in your build, and why did you read it that way?
- Why is the inventory generated? Show the template.
- What happens if you change a VM setting and run `apply` again? When do you need destroy + apply?

### Ansible and CIS tailoring (20% of the grade)
- Draw the variable precedence ladder. Where do Lockdown's rule switches live, and why does that let `group_vars` override them?
- How did you pin the role and collections, and why pin at all?
- **List every CIS override in your `group_vars`.** For each one, can you say:
  - the rule number and what it checks,
  - why you changed or disabled it,
  - the risk you accept, and anything that reduces it (a compensating control),
  - who would sign off in a real organisation?
- Which of your exceptions would an auditor push back on? *(Usually: anything that weakens SSH, passwords or sudo so automation keeps working, and audit tests switched off.)*
- Why did Ansible need a sudo password after hardening but not before?

> **Tip:** put a short comment above every line in `group_vars` with the rule number and the reason. If you cannot write the reason, you probably should not override the rule.

### Goss audit
- Where do the tests come from, and how do you make sure they match your hardening role version?
- How is the score calculated, and what is your gate?
- What did you turn off (heavy tests, concurrency) and how does that affect how much the score means?
- Name three tests that still fail and what you would do about each.

### Jenkins
- Where are your secrets, and how do they reach Terraform and Ansible without being written to disk or Git?
- What runs in `post { always }` and why "always"?
- What does "fails loudly" look like in your pipeline?
- What user does Jenkins run as, and what did you have to change because of that?

### Open requirements (one decision record each)
- **Lint:** why does the same check run in pre-commit *and* in Jenkins?
- **Code security:** what does your scanner miss? What do you do if a real secret is found in history? *(Rotate it; deleting the file is not enough.)*
- **SBOM:** what does it not show? Why is it named with the image version?
- **Vulnerability gate:** your scan finds 40 Highs. What does the pipeline do, and who decides? How do you document an accepted vulnerability, and when does the acceptance expire?
- **Placement:** why does each check run where it does and not earlier?

---

## AlmaLinux 9 vs 10: what changes

Most of the pipeline is the same. These are the differences we found. For the step-by-step list of files to edit, see [almalinux-9.md](almalinux-9.md).

| Topic | AlmaLinux 9 | AlmaLinux 10 (this repo) |
|---|---|---|
| Lockdown role | `RHEL9-CIS` (latest checked: 2.5.0) | `RHEL10-CIS` 1.2.0 |
| Variable prefix | `rhel9cis_*` (e.g. `rhel9cis_rule_5_1_20`) | `rhel10cis_*` |
| Level 2 default in the role | **on** (`rhel9cis_level_2: true`), set it to false for L1 | check your role defaults |
| CIS benchmark | CIS AlmaLinux OS 9 | CIS AlmaLinux OS 10 v1.0.0 |
| Audit pack | `RHEL9-CIS-Audit` (branch `benchmark_v2.0.0`, still plain Goss) | `RHEL10-CIS-Audit` (branch `benchmark_1.0.1`) |
| ansible-core from the OS (matters only for the **host**) | 2.14.x, **too old** for RHEL9-CIS 2.5.0 (needs ≥ 2.16.1) | 2.16.x, works |
| Fix for that | Python 3.12 venv with ansible-core 2.16 (or pin an older RHEL9-CIS such as 2.2.0) | not needed |
| Extra collection | RHEL9-CIS also needs `community.crypto` (pin a 2.x release such as 2.26.9; 3.x needs ansible-core 2.17+) | not needed |
| AlmaLinux GPG key in RPM db | `gpg-pubkey-b86b3716`, file `RPM-GPG-KEY-AlmaLinux-9` | `gpg-pubkey-c2a1e572`, file `RPM-GPG-KEY-AlmaLinux-10` |
| RPM database path (matters for the SBOM copy step) | `/var/lib/rpm` | `/usr/lib/sysimage/rpm` |
| `virt-install --osinfo` (manual test VMs) | `almalinux9` | `almalinux10` |

Same in both: the rule numbers we used as examples (**1.1.2.1.4** `/tmp noexec`, **5.1.20** `PermitRootLogin`), Packer `cpu_model = "host"` (the default CPU model is too old for modern EL), and Syft/Grype commands apart from `--distro almalinux:9`.

If your colleague's code is AlmaLinux 9 and yours is 10, compare variable names and paths first: copying `rhel9cis_` lines into a RHEL10-CIS project silently does nothing, because the role never reads them.

---

## Before you say "done", check

- [ ] `git log` tells the story in meaningful commits
- [ ] No private keys, passwords, hashes, `.tfstate` or qcow2 in Git (`gitleaks git` is clean)
- [ ] Every `group_vars` override has a rule number and a reason
- [ ] Every `.grype.yaml` entry has a reason and a review date that has not passed
- [ ] You can run the pipeline from zero on a clean host using only your README
