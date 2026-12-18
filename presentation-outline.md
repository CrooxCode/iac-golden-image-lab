# Presentation outline (about 20 minutes + Q&A)

Tip: start the Jenkins run (`IMAGE_VERSION=0.4`, `BUILD_IMAGE=false`, about 15 minutes) **before** you begin talking, so it finishes during the talk. Have a recording or screenshots of the last green run as a backup.

| # | Time | Section | What to show / say |
|---|---|---|---|
| 1 | 1 min | **Goal** | ISO in, two hardened VMs out, at least 90% CIS L1, rebuildable from zero. Result: 96.5% on both VMs. |
| 2 | 2 min | **Pipeline diagram** | The Mermaid diagram from the README. Walk left to right: check code, build image, check image, deploy, harden, audit, archive, cleanup. |
| 3 | 2 min | **Kick off / show the live run** | Jenkins "Build with Parameters": explain `IMAGE_VERSION` and `BUILD_IMAGE`. Show credentials are IDs only, no secrets in the repo. |
| 4 | 3 min | **Golden image** | Packer + Kickstart: UEFI, LVM with separate `/home`, `/var`, `/var/tmp`, `/var/log`, `/var/log/audit`; cloud-init; unhardened on purpose (hardening is Ansible's job, so one image serves L1 and L2). Version in the file name. Gotcha: Packer serves `03-packer/http/ks.cfg`. |
| 5 | 2 min | **Terraform + inventory** | 2 VMs x 3 disks, cloud-init disk, state in `/var/lib/terraform-state/lab` (outside workspace, why). Inventory comes from Terraform outputs. `destroy` leaves nothing. |
| 6 | 4 min | **Ansible + CIS tailoring (20% of the grade)** | Lockdown RHEL10-CIS 1.2.0 pinned in `requirements.yml`, never edited. Variable precedence ladder: role defaults < group_vars < host_vars < play vars < role vars < extra-vars. Lockdown's rule switches are role defaults, so `group_vars` can override them. Show your `group_vars` overrides and the reason for each. Show one CIS card (/tmp noexec or PermitRootLogin) before vs after. |
| 7 | 2 min | **Goss audit** | Pinned audit pack, JSON report, assert >= 90%. 96.5% both. Heavy tests off because of 8 GB RAM (with heavy tests: 94.6%). |
| 8 | 3 min | **Open requirements (one slide each, 45 s)** | 001 pre-commit: same command laptop and Jenkins. 002 gitleaks + Checkov: no libvirt rules, so mitigations. 003 Syft CycloneDX, rpmdb at `/usr/lib/sysimage/rpm`. 004 Grype `--only-fixed --fail-on high`, real exception story: 25 kernel CVEs, rc 2 then rc 0, fixed in v0.4. |
| 9 | 1 min | **Back to the live run** | Green pipeline, archived artifacts: Goss JSON, SBOM, Grype, gitleaks, Checkov. |
| 10 | 1 min | **Lessons learned** | Host clock broke the password-age rule; Jenkins runs as its own user; libvirt cloud-init disk needs destroy+apply; 8 GB RAM limits. |

## Be ready to answer (from the brief)

**"Your scan finds 40 high-severity vulnerabilities in the base image. What does your pipeline do, and who decides?"**
The Grype gate fails the build before Terraform deploys anything. First rebuild the image: `dnf update` in Kickstart `%post` picks up any fix that exists. For anything still open, the system owner decides whether to accept the risk and the security team signs off; the entry goes in `.grype.yaml` with reason and review date. The pipeline never decides by itself. I actually did this with 25 kernel CVEs.

**"What does your SBOM not show?"**
Only RPMs in the unhardened golden image. Not files added by hand, pip packages outside RPM, packages Ansible adds later (`tar`, `goss`, `aide`), configuration, running services, firmware, or updates made after build.

**"Why does each check run where it does and not earlier?"**
Lint and secret scan run first because they only need the code and they are cheap. SBOM and Grype can only run once the image exists, and must run before deploy. Goss can only run after hardening. Each check runs at the earliest point where its input exists.

**"Which of your CIS exceptions would an auditor push back on?"**
Prepare this from your own `group_vars` overrides and the failed Goss tests. Likely candidates: heavy audit tests switched off (the score is from a smaller test set), any SSH or password rule relaxed so Ansible can keep logging in, and rules skipped for lab convenience. For each, have the reason and the compensating control ready.

**Other likely questions:** Why Syft + Grype and not Trivy? Why `--only-fixed`? What happens to Terraform state if the Jenkins workspace is wiped? How do you rotate a leaked key? What would change for AlmaLinux 9 (RHEL9-CIS role, `rhel9cis_*` variables)?
