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

---

## Pipeline diagram

```mermaid
flowchart TD
    A[Checkout from GitHub<br/>deploy key: github-deploy] --> B[Lint<br/>pre-commit run --all-files<br/>yamllint · ansible-lint · terraform fmt · packer fmt]
    B --> C[Security scan<br/>gitleaks full history · Checkov Ansible + Terraform]
    C --> D{BUILD_IMAGE?}
    D -- true --> E[Packer + Kickstart<br/>alma10-golden-v IMAGE_VERSION .qcow2]
    E --> F[SBOM<br/>virt-copy-out rpmdb -> Syft -> CycloneDX]
    F --> G{Grype gate<br/>fixable High/Critical<br/>not in .grype.yaml?}
    G -- yes --> X[FAIL build]
    G -- no --> H
    D -- false --> H[Terraform apply<br/>2 VMs x 3 disks · cloud-init<br/>state: /var/lib/terraform-state/lab]
    H --> I[Inventory<br/>generated from Terraform outputs]
    I --> J[Harden<br/>Ansible Lockdown RHEL10-CIS 1.2.0]
    J --> K{Goss audit<br/>score >= 90% ?}
    K -- no --> X
    K -- yes --> L[Archive reports<br/>Goss · SBOM · Grype · gitleaks · Checkov]
    L --> M[post always: cleanup]
    X --> M
```

Any failing stage stops the pipeline ("fails loudly"); `post { always }` still runs cleanup and archives whatever reports exist.

---

## Repository layout

```
.
├── Jenkinsfile                 # the one declarative pipeline (params IMAGE_VERSION, BUILD_IMAGE)
├── .pre-commit-config.yaml     # lint + gitleaks hooks (same command locally and in Jenkins)
├── .yamllint                   # yamllint rules and ignored paths
├── .grype.yaml                 # accepted vulnerabilities, each with reason + review date
├── .gitignore                  # tfstate, .terraform/, images, logs, reports/, downloaded role
├── 02-kickstart/               # original Kickstart (reference copy)
├── 03-packer/                  # Packer template + variables (image version lives here)
│   └── http/ks.cfg             # the Kickstart Packer actually serves to the installer
├── 04-terraform/               # libvirt provider, 2 VMs, 3 disks, cloud-init, inventory output
│   └── templates/              # cloud-init, inventory and q35 SATA cdrom XSLT templates
├── 06-ansible/
│   ├── ansible.cfg
│   ├── .ansible-lint           # production profile, offline, excludes roles/rhel10cis
│   ├── requirements.yml        # Lockdown role + collections, all pinned
│   ├── inventory/              # hosts.yml (generated, gitignored), group_vars/, host_vars/
│   ├── harden.yml              # runs the Lockdown role
│   └── audit.yml               # installs goss, runs the pinned audit pack, fetches + asserts
├── 07-goss/run_goss.sh         # runs the CIS audit pack on a VM, JSON output
├── docs/decisions/             # one decision record per open requirement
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
