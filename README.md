# Golden Image to Hardened VM Pipeline

A Jenkins pipeline that starts from an **AlmaLinux 10 ISO** and ends with **two hardened, audited VMs** that are at least **90% CIS Level 1** compliant. Everything can be destroyed and rebuilt from zero with one pipeline run.

| Step | Tool | What it does |
|---|---|---|
| Golden image | Packer + Kickstart | Installs AlmaLinux 10 from the ISO (UEFI, LVM with CIS partition layout, cloud-init) and saves an **unhardened, versioned qcow2** |
| SBOM + vuln gate | Syft + Grype | Lists every package in the image (CycloneDX) and fails on fixable High/Critical CVEs |
| Infrastructure | Terraform (libvirt) | Creates 2 headless UEFI VMs with 3 disks each from the image, plus a cloud-init disk |
| Inventory | Terraform `templatefile` | Writes the Ansible inventory from Terraform outputs (never by hand) |
| Hardening | Ansible + Lockdown RHEL10-CIS | Applies CIS Level 1 Server. Tailoring only through `group_vars` / play vars / extra-vars |
| Audit | Goss + RHEL10-CIS-Audit | Checks the result and writes a JSON report; fails under 90% |
| Quality + security | pre-commit, yamllint, ansible-lint, fmt, gitleaks, Checkov | Run before anything is built |

**Final result (v0.4, green Jenkins run):** CIS L1 **96.5% on both VMs** (target 90%).


## Start here (new to this repo?)

This repo was built step by step by a cadet learning CI/CD, so it is written for people in the same position. You do not need to understand everything at once. Read it in this order:

1. **This page, top to bottom.** The table above and the diagram below show the whole journey: ISO in, hardened VMs out.
2. **"What each stage does"** (just below the diagram). One short paragraph per stage: what it does, why it exists, and which folder holds its code.
3. **The folder READMEs, in number order:** `02-kickstart/` → `03-packer/` → `04-terraform/` → `06-ansible/` → `07-goss/`. The numbers follow the order the pipeline runs. Each folder README says what the files do, how to run that step by hand, and the errors we actually hit.
4. **`Jenkinsfile`.** Once you know the steps, the Jenkinsfile is just those same steps glued together. Every stage is plain shell you can copy into a terminal.
5. **`docs/decisions/`.** Why each security and quality tool was picked, and what it does *not* catch.
6. **`docs/explain-your-own-work.md`.** If you built your own version, use it to practise explaining it. It also lists what is different on AlmaLinux 9.
7. **`docs/almalinux-9.md`.** Your VMs run AlmaLinux 9? This is a step-by-step checklist of the exact files and lines to change. The host can stay on AlmaLinux 10.

A few words you will see everywhere:

| Word | Plain meaning |
|---|---|
| **Golden image** | A ready-made VM disk (qcow2 file) that every VM is copied from, like a template |
| **Hardening** | Changing settings to make a system harder to attack (here: following the CIS benchmark) |
| **CIS Level 1** | A published list of security settings that are safe for most servers |
| **Idempotent** | Running it twice changes nothing the second time; Ansible and Terraform aim for this |
| **Gate** | A check that stops the pipeline if the result is not good enough |
| **SBOM** | "Software bill of materials": the list of every package in the image |
| **State (Terraform)** | Terraform's memory of what it created, so it can update or destroy it later |

---

## Pipeline diagram

```mermaid
flowchart TD
    A[Checkout<br/>deploy key: github-deploy] --> B[Dependencies<br/>Lockdown 1.2.0 + collections from requirements.yml]
    B --> C[Lint<br/>pre-commit: yamllint · ansible-lint · terraform/packer fmt · gitleaks]
    C --> D[Code security<br/>gitleaks full history · Checkov]
    D --> E[Destroy old VMs<br/>terraform destroy: always start from zero]
    E --> F{BUILD_IMAGE?}
    F -- true --> G[Packer + Kickstart<br/>alma10-golden-vIMAGE_VERSION.qcow2 → pool]
    F -- false --> H
    G --> H[SBOM<br/>virt-copy-out rpmdb → Syft → CycloneDX]
    H --> I{Grype gate<br/>fixable High/Critical<br/>not in .grype.yaml?}
    I -- found --> X[FAIL build]
    I -- none --> J[Deploy VMs<br/>Terraform: 2 VMs x 3 disks · cloud-init · inventory<br/>state: /var/lib/terraform-state/lab]
    J --> K[Harden<br/>Ansible Lockdown RHEL10-CIS · reboot]
    K --> L{Goss audit<br/>score ≥ 90%?}
    L -- no --> X
    L -- yes --> M[post always: archive reports + clean workspace]
    X --> M
```

Any failing stage stops the pipeline ("fails loudly"); `post { always }` still runs cleanup and archives whatever reports exist.


---

## What each stage does

The stage names match the `Jenkinsfile`. "Why" is the part to be able to explain.

| # | Stage | What it does | Why it is there | Code lives in |
|---|---|---|---|---|
| 1 | **Checkout** | Clones this repo using the read-only `github-deploy` key | Jenkins always builds exactly what is in Git, nothing from someone's laptop | Jenkins job config |
| 2 | **Dependencies** | `ansible-galaxy` installs the Lockdown role and collections at the versions pinned in `requirements.yml` | Pinned versions mean the same hardening every run; the role is downloaded, never edited | `06-ansible/requirements.yml` |
| 3 | **Lint** | `pre-commit run --all-files`: yamllint, ansible-lint, `terraform fmt`, `packer fmt`, gitleaks | Catch typos in seconds, before a 9-minute image build | `.pre-commit-config.yaml`, `.yamllint`, `06-ansible/.ansible-lint` |
| 4 | **Code security** | gitleaks scans the whole Git history for secrets; Checkov scans Ansible and Terraform for insecure settings | A leaked key in history is a real breach, even if the file was deleted | Jenkinsfile + decision 002 |
| 5 | **Destroy old VMs** | `terraform destroy` | Every run proves "rebuild from zero" and leaves nothing old behind | `04-terraform/` |
| 6 | **Build golden image** (only if `BUILD_IMAGE=true`) | Packer boots the ISO, Kickstart installs AlmaLinux unattended, result is `alma10-golden-v<IMAGE_VERSION>.qcow2` copied into the libvirt pool | One tested, versioned starting point for every VM. Left **unhardened** on purpose so Ansible controls all hardening | `03-packer/` (+ `03-packer/http/ks.cfg`) |
| 7 | **SBOM + vulnerability gate** | Copies the RPM database out of the image, Syft writes a CycloneDX SBOM, Grype fails the build on fixable High/Critical CVEs not listed in `.grype.yaml` | Know what is in the image and stop a vulnerable image before it is deployed | Jenkinsfile, `.grype.yaml`, decisions 003 + 004 |
| 8 | **Deploy VMs** | `terraform apply`: 2 UEFI VMs x 3 disks, cloud-init disk (user, SSH key, hostname), writes `06-ansible/inventory/hosts.yml` from outputs | Infrastructure as code: same VMs every time; inventory can never be out of date | `04-terraform/` |
| 9 | **Harden + audit** | Ansible runs Lockdown RHEL10-CIS (`harden.yml`), reboots, then `audit.yml` runs Goss and fails under 90% | Hardening without proof is a guess; the audit is the proof and a machine-readable report | `06-ansible/`, `07-goss/` |
| - | **post { always }** | Archives reports (Goss, SBOM, Grype, gitleaks, Checkov) and cleans the workspace, even when a stage failed | You always get the evidence, and the next run starts clean | `Jenkinsfile` |

---

## Repository layout

```
.
├── Jenkinsfile                 # the one declarative pipeline (params IMAGE_VERSION, BUILD_IMAGE)
├── .pre-commit-config.yaml     # lint + gitleaks hooks (same command locally and in Jenkins)
├── .yamllint                   # yamllint rules and ignored paths
├── .grype.yaml                 # accepted vulnerabilities, each with reason + review date
├── .gitignore                  # tfstate, .terraform/, images, logs, reports/, downloaded role
├── 02-kickstart/               # original Kickstart (reference copy)   - has its own README.md
├── 03-packer/                  # Packer template + variables (image version lives here) - README.md
│   └── http/ks.cfg             # the Kickstart Packer actually serves to the installer
├── 04-terraform/               # libvirt provider, 2 VMs, 3 disks, cloud-init, inventory output - README.md
│   ├── ansible_ssh.pub         # PUBLIC key for cloud-init (safe to commit)
│   └── templates/              # cloud-init, inventory and q35 SATA cdrom XSLT templates
├── 06-ansible/                 # README.md explains variable precedence and CIS tailoring
│   ├── ansible.cfg
│   ├── .ansible-lint           # production profile, offline, excludes roles/rhel10cis
│   ├── requirements.yml        # Lockdown role + collections, all pinned
│   ├── inventory/              # hosts.yml (generated, gitignored), group_vars/, host_vars/
│   ├── harden.yml              # runs the Lockdown role
│   ├── audit.yml               # installs goss, runs the pinned audit pack, fetches + asserts
│   ├── site.yml + roles/motd/  # practice role (variable precedence exercise)
│   └── first.yml               # first practice playbook
├── 07-goss/                    # README.md + run_goss.sh (runs the CIS audit pack, JSON output)
├── docs/
│   ├── decisions/              # one decision record per open requirement
│   ├── explain-your-own-work.md # questions to practise explaining your own version
│   └── almalinux-9.md          # how to adapt this repo for AlmaLinux 9 VMs
└── notes/                      # learning notes, CIS rule cards
```

No secrets, `.tfstate`, images or reports are committed. Reports are archived in Jenkins.

---

## Tool versions (all pinned)

| Tool | Version |
|---|---|
| Host OS | AlmaLinux 10.3 (VMs: AlmaLinux 10) |
| Packer | 1.16.3 |
| Terraform | 1.17.3 (provider `dmacvicar/libvirt` ~> 0.8.3) |
| ansible-core | 2.16.19 (OS package) |
| Ansible Lockdown RHEL10-CIS | 1.2.0 |
| community.general / ansible.posix | 11.4.10 / 2.2.2 |
| Goss | 0.4.10 |
| RHEL10-CIS-Audit | branch `benchmark_1.0.1`, pinned commit |
| pre-commit-hooks | v5.0.0 |
| gitleaks | 8.30.1 |
| Checkov | 3.4.15 |
| Syft / Grype | 1.58.0 / 0.124.0 |
| Jenkins | LTS, Java 21 |

---

## Run it from zero

### 1. Host packages and libvirt

```bash
# KVM, libvirt and tools to inspect disk images without booting them
sudo dnf install -y qemu-kvm libvirt virt-install guestfs-tools \
  policycoreutils-python-utils git tar python3-jmespath java-21-openjdk
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt,kvm "$USER"

# Talk to the system libvirt (where the VMs live), not the per-user one
echo 'export LIBVIRT_DEFAULT_URI=qemu:///system' >> ~/.bashrc && source ~/.bashrc
virsh net-start default; virsh net-autostart default
```

Storage pool on `/home` (more space than `/`), with the right SELinux label:

```bash
sudo mkdir -p /home/libvirt/lab /home/libvirt/isos
sudo semanage fcontext -a -t virt_image_t '/home/libvirt(/.*)?'
sudo restorecon -Rv /home/libvirt
virsh pool-define-as lab dir --target /home/libvirt/lab
virsh pool-start lab && virsh pool-autostart lab
sudo chgrp libvirt /home/libvirt/lab && sudo chmod g+w /home/libvirt/lab
```

Download the **AlmaLinux 10 minimal ISO** into `/home/libvirt/isos/` and check its sha256 against the one in the Packer variables.

### 2. Time and clock (important)

```bash
sudo timedatectl set-timezone Asia/Manila     # your real timezone
sudo systemctl enable --now chronyd
sudo timedatectl set-ntp true
```

A wrong host clock made CIS password-age rules expire the `ansible` password right after hardening. See Lessons learned.

### 3. Build tools

```bash
# Packer and Terraform from the HashiCorp repo
sudo dnf config-manager --add-repo https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo
sudo dnf install -y packer-1.16.3 terraform-1.17.3
sudo dnf install -y ansible-core          # 2.16.x on AlmaLinux 10

# Python linters + Checkov in one isolated venv (keeps pip from breaking system packages)
sudo python3 -m venv /opt/ci-venv
sudo /opt/ci-venv/bin/pip install pre-commit yamllint ansible-lint checkov==3.4.15

# Single-binary scanners in /usr/local/bin (readable by the jenkins user)
curl -sSfL https://raw.githubusercontent.com/anchore/syft/main/install.sh  | sudo sh -s -- -b /usr/local/bin v1.58.0
curl -sSfL https://raw.githubusercontent.com/anchore/grype/main/install.sh | sudo sh -s -- -b /usr/local/bin v0.124.0
curl -sSfLO https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz
sudo tar -xzf gitleaks_8.30.1_linux_x64.tar.gz -C /usr/local/bin gitleaks
```

### 4. Terraform state outside the workspace

```bash
sudo mkdir -p /var/lib/terraform-state/lab
sudo chown jenkins:jenkins /var/lib/terraform-state/lab   # after Jenkins is installed
```

`04-terraform/providers.tf` uses `backend "local" { path = "/var/lib/terraform-state/lab/terraform.tfstate" }`, so deleting the Jenkins workspace never loses track of the VMs.

### 5. Jenkins

```bash
sudo curl -o /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/rpm-stable/jenkins.repo
# import the current signing key listed on https://pkg.jenkins.io/rpm-stable/ (the 2023 key has expired)
sudo dnf install -y jenkins
sudo usermod -aG libvirt,kvm jenkins            # Jenkins runs as its own user and must reach libvirt
sudo systemctl edit jenkins                      # add: [Service] Environment="JAVA_OPTS=-Djava.awt.headless=true -Xmx768m"
sudo systemctl enable --now jenkins
```

Open `http://localhost:8080`, unlock with `/var/lib/jenkins/secrets/initialAdminPassword`, install suggested plugins.

**Credentials** (Manage Jenkins > Credentials). Paste keys with a text editor, not straight from the browser (pasting broke the key format once).

| ID | Type | Used for |
|---|---|---|
| `github-deploy` | SSH username with private key | Read-only deploy key to clone the repo |
| `vm-ssh-key` | SSH username with private key | Ansible SSH into the VMs as `ansible` |
| `ansible-become-pass` | Secret text | sudo password for Ansible `become` |
| `tf-ansible-pw-hash` | Secret text | Password hash for the `ansible` user, passed to cloud-init as `TF_VAR_*` |

**Job:** New Item > Pipeline > "Pipeline script from SCM" > Git, URL `git@github.com:CrooxCode/iac-golden-image-lab.git`, credential `github-deploy`, script path `Jenkinsfile`.

### 6. Run the pipeline

Build with Parameters:

| Parameter | Meaning |
|---|---|
| `IMAGE_VERSION` | Image version, e.g. `0.4`. Names the qcow2, the SBOM and what Terraform deploys |
| `BUILD_IMAGE` | `true` = run Packer, SBOM and Grype gate first. `false` = reuse the existing image of that version |

A full run with `BUILD_IMAGE=true` takes roughly 25 to 35 minutes on an 8 GB laptop (Packer about 9 minutes).

### Running stages by hand

Every stage is plain shell in the `Jenkinsfile`, so you can copy any `sh` step and run it in a terminal from the repo root. Developers should also run `pre-commit install` once after cloning so lint and gitleaks run on every commit.

---

## Results and archived artifacts

From the green run with `IMAGE_VERSION=0.4`:

| Artifact | Content |
|---|---|
| `goss_vm-a.json`, `goss_vm-b.json` | CIS L1 audit: **96.5%** pass on both VMs (target 90%) |
| `sbom-alma10-golden-v0.4.cdx.json` | CycloneDX SBOM, 442 packages |
| Grype report | Gate passed (no fixable High/Critical outside `.grype.yaml`) |
| gitleaks report | 24 commits, no leaks |
| Checkov report | Ansible 6 passed / 0 failed; no libvirt rules for Terraform (see decision 002) |

Heavy audit tests (`run_heavy_tests`) are **off** in the pipeline: on an 8 GB host Goss ran out of memory holding their output. With heavy tests on, vm-a scored 94.6%.

---

## Lessons learned

- **Packer serves `03-packer/http/ks.cfg`, not `02-kickstart/ks.cfg`.** Edits to the wrong copy silently did nothing.
- **Host clock matters for CIS.** The host timezone was New York but the clock showed Manila wall time with NTP off (13 hours ahead). The password "last changed" date ended up in the future and a CIS password-age rule expired the `ansible` password. Fix: correct timezone + chronyd + NTP.
- **libvirt cannot change the cloud-init disk bus in place.** Changing it (or the image version) needs `terraform destroy` then `apply`, not an in-place update. q35 machine type + SATA cdrom (via XSLT) was needed for AlmaLinux 10 to see the cloud-init disk.
- **Jenkins runs as its own user.** Every path it touches (pool, ISO, state dir, tools, temp dirs) needs the right owner or group. The audit temp dir is per user (`/tmp/rhel10-audit-<user>`) to avoid "dubious ownership" Git errors.
- **PATH order:** `/opt/ci-venv/bin` goes at the **end** of PATH so the system `ansible-core 2.16` is used, not a newer one pulled in by ansible-lint.
- **8 GB RAM is the main limit.** Goss concurrency is lowered, heavy tests are off, and right after a Packer build a VM can miss its DHCP lease on first boot. A rerun with `BUILD_IMAGE=false` passes.
- **Pinned everything.** Galaxy failed with an API error on ansible-core 2.16, so the role and collections are installed from Git tags in `requirements.yml`. The newest community.general needs ansible-core 2.19, so 11.4.10 is pinned.

## Known limitations / next steps

- Remove the 25 kernel CVEs from `.grype.yaml` now that v0.4 ships kernel 264.28.1 (see decision 004).
- Remove the duplicate Kickstart so there is only one source of truth.
- Run Goss before hardening too, for a before/after score (stretch goal).

## Decision records

- [001 Code quality: lint and pre-commit](docs/decisions/001-lint-precommit.md)
- [002 Code security: gitleaks and Checkov](docs/decisions/002-code-security.md)
- [003 SBOM: Syft, CycloneDX](docs/decisions/003-sbom.md)
- [004 Vulnerability gate: Grype and accepted vulnerabilities](docs/decisions/004-vulnerability-gate.md)

## Guides for cadets

- [Explaining your own version](docs/explain-your-own-work.md)
- [Adapting this repo for AlmaLinux 9](docs/almalinux-9.md)

---

*This is Cadet04 signing off. I wish all cadets the best of luck in their careers. May this guide prove useful to them, and maybe even to future aspiring cadets. Thank you for the friendships and the memories!*
