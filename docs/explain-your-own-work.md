# Explaining your own version

This repo is one cadet's version. Yours will be different, and that is fine: the brief says *"we care more about why you picked something than what you picked"* and *"a simple tool you can defend beats a popular tool you can't explain."*

Use this page to check you can explain **your** pipeline. Each question below has a sample answer from this repo. Read the question, try to answer it out loud first, then compare with the sample. If you can't answer it, that's the part to read again (the folder READMEs and `docs/decisions/` have the details).

## A simple pattern for any choice

When someone asks "why did you do X?", answer in four short parts:

1. **The problem:** what goes wrong without it.
2. **What I picked:** the tool or setting.
3. **What else I looked at,** and why I did not pick it.
4. **What it does not cover** (its limits).

Example: *"Terraform state can be lost if Jenkins wipes the workspace, and then I can't destroy the old VMs. So I keep it in `/var/lib/terraform-state/lab`. A remote backend like S3 would be better for a team, but it isn't free on a laptop. The limit: if the laptop disk dies, the state is gone too."*

---

## Questions per stage, with sample answers

Each question has a **sample answer based on this repo**. Use it as a model, then say it in your own words and change the details to match **your** build (your versions, your file names, your numbers). If your build is different, that's fine, as long as you can say why.

### Golden image (Kickstart + Packer)

**Q: Why build your own image instead of using the AlmaLinux cloud image?**
> The cloud image uses plain partitions, with no LVM and no separate `/var`, `/var/log`, `/home` and so on. CIS wants those as separate mount points, and you can't change the partition layout after install without reinstalling. Building my own image with Kickstart gives me the CIS layout from the start, and the brief asks for Packer + Kickstart anyway.

**Q: Which mount points are separate LVs, and which mount options did you set? Why can't Ansible fix this later?**
> `/home`, `/var`, `/var/tmp`, `/var/log` and `/var/log/audit` are their own logical volumes, with `nodev`, `nosuid` and `noexec` where CIS asks for them. `/tmp` is a tmpfs. Separate volumes mean a full log disk can't fill `/` and crash the system, and `noexec` stops programs being run from places like `/var/tmp`. Ansible can change mount *options*, but it can't create new partitions on a running system. That has to happen at install time.

**Q: Why is the image unhardened?**
> So all hardening lives in one place, Ansible, where it's readable, versioned and can be tuned per environment with `group_vars`. The same image can then be hardened to Level 1, Level 2, or not at all for testing. If I hardened inside the image too, I'd have two places to look when something breaks. The brief also asks for an unhardened image.

**Q: Where does the version number come from, and where else does it appear?**
> From the `IMAGE_VERSION` Jenkins parameter (or `version` in `variables.pkr.hcl` when run by hand). The same number is in the qcow2 name `alma10-golden-v0.4.qcow2`, the SBOM name `sbom-alma10-golden-v0.4.cdx.json`, and the Terraform `image_version` variable. So for any VM I can tell which image it came from and which SBOM describes it.

**Q: Which Kickstart file does Packer actually use?**
> `03-packer/http/ks.cfg`. Packer runs a small web server and the installer downloads the file from it. `02-kickstart/ks.cfg` is an older copy from the learning lab. I once edited the wrong one and nothing changed.

### Terraform

**Q: What is Terraform state, where is yours, and why there?**
> State is Terraform's record of what it created, so it can update or destroy those things later. Mine is in `/var/lib/terraform-state/lab/terraform.tfstate`. It isn't in the Jenkins workspace, because that gets wiped and Terraform would lose track of the VMs. It isn't in Git either, because state can contain sensitive values like the password hash. The limit: if the laptop disk dies, the state is gone. A team would use a remote backend.

**Q: How does a VM get its hostname, SSH key and password? What is cloud-init?**
> cloud-init is a program in the image that runs on first boot and reads settings from a small virtual CD. Terraform builds that CD per VM from `templates/cloud_init.yml.tftpl`. It sets the hostname, puts the public SSH key for the `ansible` user in place, and sets that user's password hash with `chpasswd`. The hash comes from a Jenkins credential as a `TF_VAR_` environment variable, so it's never in Git.

**Q: What does "3 disks" mean in your build, and why did you read it that way?**
> Each VM has 3 disks: the OS disk (a thin copy of the golden image) plus 2 data disks of 5 GiB. I read it as per VM because the guide's diagram says "2 headless VMs · UEFI · 3 disks" next to the VMs. *(If you read it differently, say so and give your reason.)*

**Q: Why is the inventory generated? Show the template.**
> VMs get their IPs from DHCP, so the IPs change every rebuild. A hand-written inventory would be wrong after the next `apply`. Terraform already knows the IPs, so `templates/inventory.yml.tftpl` turns its outputs into `06-ansible/inventory/hosts.yml`. Ansible always talks to the VMs that actually exist, and the file is gitignored because it's generated.

**Q: What happens if you change a VM setting and run `apply` again? When do you need destroy + apply?**
> Terraform compares the code with the state and changes only the difference. Some changes can be made in place, some need the VM replaced. libvirt can't swap the cloud-init disk on an existing VM, so changing cloud-init or the image needs destroy + apply. The pipeline always runs destroy first anyway, which also proves the "rebuild from zero" requirement every run.

### Ansible and CIS tailoring (20% of the grade)

**Q: Draw the variable precedence ladder. Where do Lockdown's rule switches live, and why does that let `group_vars` override them?**
> From weakest to strongest: role defaults < group_vars < host_vars < play vars < role vars < extra-vars (`-e`). Lockdown puts every rule switch and setting in its role **defaults**, the weakest level. So anything I set in `group_vars/lab.yml` wins, without editing the upstream role. I proved the ladder with a small `motd` practice role. One surprise: play vars beat host_vars.

**Q: How did you pin the role and collections, and why pin at all?**
> In `requirements.yml`: role `rhel10cis` at Git tag `1.2.0`, `community.general` 11.4.10 and `ansible.posix` 2.2.2, also from Git tags. Pinning means every run hardens with exactly the same code. If upstream changes a rule tomorrow, my build doesn't change until I choose to update. I took the latest release tag, but I didn't use a moving branch.

**Q: List every CIS override in your `group_vars`, and for each: rule, why, risk, who signs off.**
> Example from this repo: `rhel10cis_authselect_custom_profile_name: cis_lab_profile`. The role default is an example name that the role refuses to run with, so I gave it a real profile name. No security is lost, it's only a name. In a real org the team lead approves changes to `group_vars` in code review, and the security team approves anything that disables a rule.
>
> *For each of your own overrides, use this pattern:* "Rule X.Y.Z checks ___. I changed it because ___. The risk is ___, which I reduce by ___. The security team / system owner would sign off."

**Q: Which of your exceptions would an auditor push back on?**
> The Goss heavy tests being off. The 96.5% score comes from a smaller test set than the full benchmark, because the full set ran out of memory on my 8 GB laptop. With heavy tests on, vm-a scored 94.6%, still above 90%. An auditor would also question anything that keeps SSH or sudo easier so automation can log in. Each needs a reason and a compensating control, such as key-only SSH.

**Q: Why did Ansible need a sudo password after hardening but not before?**
> Before hardening, the `ansible` user had passwordless sudo from the Kickstart file. A CIS rule removes `NOPASSWD`, so after Lockdown sudo asks for a password. I set that password through cloud-init, and Ansible gets it from the `ansible-become-pass` Jenkins credential (or `-K` by hand). The role also checks first that the account isn't locked, so I don't lock myself out.

### Goss audit

**Q: Where do the tests come from, and how do you make sure they match your hardening role version?**
> From Ansible Lockdown's `RHEL10-CIS-Audit` repo, made by the same people as the hardening role and using the same rule numbers. I pinned branch `benchmark_1.0.1` to one commit. It's the last branch that still works with plain Goss (newer ones use a different tool called syver), and it matches the CIS 10 v1.0.0 benchmark my role implements.

**Q: How is the score calculated, and what is your gate?**
> Score = (tests minus failed tests) ÷ tests, read from the `summary` of the Goss JSON report. `audit.yml` fails the pipeline if any VM scores below 90%. Both VMs scored 96.5%.

**Q: What did you turn off, and how does that affect how much the score means?**
> Heavy tests (whole-filesystem scans) are off, and concurrency is lowered to 2, because Goss ran out of memory on my 8 GB host. Lower concurrency only makes it slower. Turning off heavy tests means fewer checks, so the score covers slightly less. I report both numbers: 96.5% without heavy tests, 94.6% with them on vm-a.

**Q: Name three tests that still fail and what you'd do about each.**
> *Open your `goss_vm-a.json`, filter for failed tests (`jq '.results[] | select(.successful==false) | .title' reports/goss_vm-a.json`) and pick three.* For each, say: what it checks, whether it can be fixed with a `group_vars` setting, or why it's accepted (for example, it needs a separate audit server or a real identity system the lab doesn't have).

### Jenkins

**Q: Where are your secrets, and how do they reach Terraform and Ansible without being written to disk or Git?**
> In Jenkins credentials: `vm-ssh-key`, `ansible-become-pass`, `tf-ansible-pw-hash`, and `github-deploy` for cloning. The Jenkinsfile loads them with `withCredentials` only inside the stage that needs them. Jenkins hides them in the log, and they reach Terraform as `TF_VAR_*` environment variables and Ansible as a temporary key file or variable. Only the public SSH key is in Git.

**Q: What runs in `post { always }` and why "always"?**
> Archiving the reports (Goss, SBOM, Grype, gitleaks, Checkov) and cleaning the workspace. "Always" means it also runs when a stage failed. That's when you need the reports most, and the next run still starts clean.

**Q: What does "fails loudly" look like in your pipeline?**
> Every check returns a non-zero exit code on failure (pre-commit, gitleaks, Checkov, Grype `--fail-on high`, the 90% assert in `audit.yml`). Jenkins stops at that stage, marks the build red and shows which stage failed. Nothing is hidden with `|| true`.

**Q: What user does Jenkins run as, and what did you have to change because of that?**
> Its own `jenkins` user, not mine. I had to add it to the `libvirt` and `kvm` groups, give it ownership of the Terraform state folder, make the storage pool group-writable, move the ISO to `/home/libvirt/isos`, install the tools in `/usr/local/bin` and `/opt/ci-venv`, and make the audit temp folder per user to avoid Git's "dubious ownership" error.

### Open requirements (one decision record each)

**Q: Lint: why does the same check run in pre-commit *and* in Jenkins?**
> Pre-commit gives me feedback in seconds on my laptop, before the mistake is even committed. But anyone can skip it with `git commit --no-verify`, so Jenkins runs the exact same command, `pre-commit run --all-files`, as the real gate. One config file means both always agree.

**Q: Code security: what does your scanner miss? What if a real secret is found in history?**
> gitleaks finds things that *look* like secrets (keys, tokens, high-randomness strings), so a weak password in a plain variable can slip through. Checkov has no rules for the libvirt Terraform provider, so for Terraform I rely on keeping secrets in Jenkins credentials and state outside the repo. If a real secret is found, deleting the file isn't enough because it stays in Git history. You **rotate** it: make a new key or password and revoke the old one.

**Q: SBOM: what does it not show? Why is it named with the image version?**
> It only lists RPM packages in the unhardened golden image. It doesn't show files copied in by hand, packages Ansible adds later (like `tar` and `goss`), configuration, running services or firmware. It carries the image version in its name so each image has exactly one matching SBOM. When a new CVE comes out, I can check which image versions are affected.

**Q: Vulnerability gate: your scan finds 40 Highs. What does the pipeline do, and who decides? How do you document an accepted vulnerability, and when does it expire?**
> The Grype gate fails and the pipeline stops before deploy. First I rebuild the image, because `dnf update` in Kickstart picks up any fix that already exists. Whatever is still open, the system owner decides whether to accept the risk and the security team signs off. It goes in `.grype.yaml` with the CVE, the reason and a review date. On the review date it's either renewed with a new reason or removed. Real example: I accepted 25 kernel CVEs because the fix wasn't in the AlmaLinux repos yet, and the next image had the fixed kernel.

**Q: Placement: why does each check run where it does and not earlier?**
> Each check runs at the earliest point where its input exists. Lint and secret scanning need only the code, so they run first, and they're cheap. The SBOM and Grype need the built image, so they run right after Packer, before deploy. Goss needs a hardened VM, so it runs after Ansible. Running a check later would waste time or deploy something bad. Running it earlier is impossible.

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
