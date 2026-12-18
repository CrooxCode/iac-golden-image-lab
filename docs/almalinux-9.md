# Adapting this repo for AlmaLinux 9

This repo builds **AlmaLinux 10** VMs. If your VMs must run **AlmaLinux 9**, about 80% stays the same: the pipeline design, Packer, Terraform, the Jenkinsfile structure, credentials, pre-commit, gitleaks and Checkov. This page lists what changes, file by file, in the order you will hit it.

> **The host can stay on AlmaLinux 10.** Only the VMs' OS changes. Jenkins, Packer, Terraform and Ansible run on the host, so their versions do not have to change.

Facts marked **(checked 2026-12-18)** were looked up in the upstream repositories on that date. Lines marked **(not tested)** are what should work but nobody has run end to end yet. Check them on your build and tell the next cadet.

---

## Quick checklist

- [ ] 1. AlmaLinux 9 ISO + checksum in `03-packer/variables.pkr.hcl`
- [ ] 2. Mirror URLs in `03-packer/http/ks.cfg`
- [ ] 3. Image name (optional) in Packer, Terraform and the Jenkinsfile
- [ ] 4. `06-ansible/requirements.yml`: RHEL9-CIS role + `community.crypto`
- [ ] 5. `harden.yml`: role name + GPG key file
- [ ] 6. `group_vars`: every `rhel10cis_` becomes `rhel9cis_`, and Level 2 off
- [ ] 7. Lint and gitignore paths: `roles/rhel10cis` becomes `roles/rhel9cis`
- [ ] 8. Audit pack: `RHEL9-CIS-Audit` branch `benchmark_v2.0.0`
- [ ] 9. SBOM step: RPM database path `/var/lib/rpm`
- [ ] 10. Grype: `--distro almalinux:9`, start with an empty `.grype.yaml`
- [ ] 11. Only if your **host** is AlmaLinux 9: ansible-core 2.16 in a venv

A quick way to find everything that mentions version 10:

```bash
cd ~/lab
grep -rnE 'rhel10|RHEL10|alma10|AlmaLinux-10|almalinux:10|almalinux/10|sysimage/rpm' \
  --exclude-dir=.git --exclude-dir=.terraform --exclude-dir=roles --exclude-dir=.ansible .
```

`grep -rn` searches every file and prints the file name and line number. `-E` lets the `|` mean "or". The `--exclude-dir` options skip folders you did not write (the downloaded role, Terraform's plugin cache, Git's internals). Every line it prints is a candidate to change.

---

## 1. Packer: the ISO

**File:** `03-packer/variables.pkr.hcl`

- `iso_path`: point it to the AlmaLinux 9 minimal ISO, e.g. `/home/libvirt/isos/AlmaLinux-9-latest-x86_64-minimal.iso`.
- `iso_checksum`: `sha256:<hash>` of **that** ISO. Get it with `sha256sum <iso>` and compare it with the `CHECKSUM` file on the mirror.
- `version`: start your own numbering, e.g. `0.1`.

Keep `cpu_model = "host"` in `alma10.pkr.hcl`. AlmaLinux 9 also needs a newer CPU model (x86-64-v2) than Packer's default.

## 2. Kickstart

**File:** `03-packer/http/ks.cfg` (the one Packer serves; see `02-kickstart/README.md`)

- Change the `url` and `repo` lines from `.../almalinux/10/BaseOS/...` and `.../10/AppStream/...` to `.../almalinux/9/BaseOS/x86_64/os/` and `.../9/AppStream/x86_64/os/`.
- The disk layout (`part`, `volgroup`, `logvol`), users, SSH key and `%post` stay the same. The CIS partition rules are the same on 9 and 10.
- Run `ksvalidator 03-packer/http/ks.cfg` afterwards.

## 3. Image name (optional but clearer)

If you rename `alma10-golden-v…` to `alma9-golden-v…`, change it **everywhere it appears**: Packer `output_directory` / `vm_name`, the Terraform `base_volume_name` in `04-terraform/main.tf`, and the copy step and SBOM file name in the `Jenkinsfile`. The grep above finds them. Keeping the old name works too, but it will confuse whoever reads your reports.

Terraform needs no other change. q35 + SATA cdrom for cloud-init should also work on 9 **(not tested)**.

## 4. Ansible requirements

**File:** `06-ansible/requirements.yml`

```yaml
roles:
  - name: rhel9cis
    src: https://github.com/ansible-lockdown/RHEL9-CIS.git
    scm: git
    version: "2.5.0"

collections:
  - name: community.general
    source: https://github.com/ansible-collections/community.general.git
    type: git
    version: "11.4.10"
  - name: ansible.posix
    source: https://github.com/ansible-collections/ansible.posix.git
    type: git
    version: "2.2.2"
  - name: community.crypto
    source: https://github.com/ansible-collections/community.crypto.git
    type: git
    version: "2.26.9"
```

- **RHEL9-CIS 2.5.0** is the latest release tag and needs **ansible-core ≥ 2.16.1** **(checked 2026-12-18)**. An AlmaLinux 10 host with ansible-core 2.16.19 meets that.
- RHEL9-CIS also needs **`community.crypto`**, which RHEL10-CIS did not **(checked)**. **2.26.9** is the newest 2.x release; 3.x needs ansible-core 2.17+.
- Then reinstall: `ansible-galaxy role install -r requirements.yml -p roles/ --force` and `ansible-galaxy collection install -r requirements.yml --force`.

## 5. harden.yml

**File:** `06-ansible/harden.yml`

- `roles: [rhel10cis]` becomes `roles: [rhel9cis]`.
- The GPG pre-task: `/etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux-10` becomes **`RPM-GPG-KEY-AlmaLinux-9`**. The key in the RPM database will be `gpg-pubkey-b86b3716` (AlmaLinux 9) instead of `c2a1e572`.
- RHEL9-CIS 2.5.0 also has its own switch `rhel9cis_force_gpg_key_import: true` (on by default) that imports the key for you **(checked)**, so the pre-task may no longer be needed. Keeping it does no harm.

## 6. group_vars (your CIS tailoring)

**File:** `06-ansible/inventory/group_vars/lab.yml` (and any `host_vars`)

- Rename **every** `rhel10cis_` variable to `rhel9cis_`. A `rhel10cis_` line in a RHEL9-CIS project is **silently ignored**: no error, it just does nothing.
  - `rhel10cis_authselect_custom_profile_name` becomes **`rhel9cis_authselect_custom_profile_name`** (same purpose; role default is `cis_example_profile`) **(checked)**.
- **Level 2 is on by default in RHEL9-CIS** (`rhel9cis_level_2: true`) **(checked)**. For a Level 1 build, add:

  ```yaml
  # Brief asks for CIS Level 1 only; Level 2 is a stretch goal
  rhel9cis_level_1: true
  rhel9cis_level_2: false
  ```

- **Rule numbers differ between benchmarks.** AlmaLinux 9 uses the CIS RHEL 9 benchmark (v2.0.0 in this role), AlmaLinux 10 uses CIS 10 v1.0.0. Some rules have the same number (1.1.2.1.4 `/tmp noexec` and 5.1.20 `PermitRootLogin` exist in both), but **check every rule you override** against `roles/rhel9cis/defaults/main/main.yml` before renaming it.

## 7. Lint and gitignore paths

Change `roles/rhel10cis` to `roles/rhel9cis` in:

- `.gitignore` (the downloaded role must not be committed)
- `.yamllint` (`ignore:` list)
- `06-ansible/.ansible-lint` (`exclude_paths:`)

If you forget this, pre-commit starts linting the upstream role and fails on code that is not yours.

## 8. Goss audit pack

**Files:** `06-ansible/audit.yml` and `07-goss/run_goss.sh`

- Repo: `https://github.com/ansible-lockdown/RHEL9-CIS-Audit.git`
- Branch: **`benchmark_v2.0.0`**, pin commit **`d9c0f2ce3be692d27d21f613030311ad7309fa9f`** (2026-11-19). This branch still uses plain Goss (`goss.yml`, no `syver` files). The `latest` branch has moved to syver, so do **not** use it with this setup **(checked 2026-12-18)**.
- In `run_goss.sh`, the values passed with `--vars-inline` change: `benchmark_os` becomes `RHEL9` and `benchmark_version` becomes `2.0.0`. These are the values upstream's own `run_audit.sh` uses on that branch **(checked)**.
- The audit pack's `vars/CIS.yml` also has `rhel9cis_level_2: true`. Make sure Level 2 tests are turned off the same way you turn off heavy tests (`--vars-inline`), or your score includes Level 2 failures **(not tested)**.
- Optional: rename the temp dir `/tmp/rhel10-audit-<user>` in `audit.yml` to `rhel9-audit-<user>`.

Goss 0.4.10 should run this pack **(not tested on 9)**. RHEL9-CIS 2.5.0's own built-in audit downloads a Goss fork v0.5.0 instead. Ours does not use that, but it is worth knowing if you see that version in the role's defaults.

## 9. SBOM: RPM database path

**File:** `Jenkinsfile` (SBOM stage)

- `virt-copy-out` must copy **`/var/lib/rpm`** (AlmaLinux 9) instead of **`/usr/lib/sysimage/rpm`** (AlmaLinux 10). If you get this wrong, Syft finds **0 packages** and the SBOM is empty.
- Rename the SBOM file to match your image, e.g. `reports/sbom-alma9-golden-v<IMAGE_VERSION>.cdx.json`.

## 10. Grype gate

**Files:** `Jenkinsfile` and `.grype.yaml`

- `--distro almalinux:10` becomes **`--distro almalinux:9`**, so Grype uses AlmaLinux 9 advisories.
- **Empty `.grype.yaml`** (keep the file, remove the entries). The 25 kernel CVEs in our file are AlmaLinux 10 specific. Never copy someone else's accepted list: each accepted vulnerability needs **your** reason and review date (see decision 004).
- Expect different numbers than ours. Run the gate once, see what fails, and decide fix (rebuild) or accept (with a reason).

## 11. Only if your host is AlmaLinux 9

AlmaLinux 9 ships **ansible-core 2.14**, which is too old for RHEL9-CIS 2.5.0. Install 2.16 in a Python 3.12 virtual environment:

```bash
sudo dnf install -y python3.12 python3.12-pip
sudo python3.12 -m venv /opt/ansible216
sudo /opt/ansible216/bin/pip install 'ansible-core>=2.16.1,<2.17' jmespath
/opt/ansible216/bin/ansible --version
```

- `python3.12 -m venv` makes a private Python folder, so the newer Ansible does not replace the system one that dnf manages.
- `'>=2.16.1,<2.17'` installs the newest 2.16, the version this repo is tested with. The upper limit stops pip from jumping to a version the pinned collections do not support.

In the `Jenkinsfile`, put this venv **first** in PATH, so its `ansible-playbook` wins over the system 2.14 (in our AlmaLinux 10 setup we did the opposite, putting the system Ansible first):

```groovy
environment {
    PATH = "/opt/ansible216/bin:${env.PATH}:/opt/ci-venv/bin"
}
```

The other option is pinning an older role, e.g. RHEL9-CIS **2.2.0**, that works with 2.14 **(not tested)**. That way you run an older benchmark, which is harder to defend.

---

## Do not change

Pipeline stages and order, Jenkins credentials, the Terraform state location, `post { always }`, the pre-commit hooks, gitleaks, Checkov, Syft and Grype versions, and the 90% gate. Your **decision records** should still be your own words: explain what *you* found on AlmaLinux 9.
