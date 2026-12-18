# 03-packer: build the golden image

## What this folder is for

**Packer** starts a temporary VM from the AlmaLinux ISO, hands the installer the Kickstart file, waits until it can SSH in, then shuts the VM down and keeps its disk. That disk is the **golden image**: `alma10-golden-v<version>.qcow2`. Every VM is later copied from it.

The image is **not hardened**. Hardening is Ansible's job. This keeps one image usable for Level 1, Level 2 or a different benchmark, and keeps all security changes in one place you can read (`06-ansible`).

## Key files

| File | What it does |
|---|---|
| `plugins.pkr.hcl` | Which Packer plugin to download (`qemu`). `packer init .` installs it |
| `alma10.pkr.hcl` | The build itself: ISO, CPU/RAM, UEFI firmware (OVMF), boot command, SSH user, output folder |
| `variables.pkr.hcl` | Values you change: ISO path, ISO sha256 checksum, SSH key path, and the **image version** |
| `http/ks.cfg` | The Kickstart Packer serves to the installer over a small built-in web server. **This is the copy that is used** |

## Run it by hand

```bash
cd 03-packer
packer init .        # download the qemu plugin (once)
packer fmt -check .  # formatting, same as the Lint stage
packer validate .    # syntax and variable check
packer build .       # about 9 minutes; output in output-alma10-v<version>/
```

Then copy the qcow2 into the libvirt pool so Terraform can use it:

```bash
sudo cp output-alma10-v<version>/alma10-golden-v<version>.qcow2 /home/libvirt/lab/
virsh pool-refresh lab
```

In Jenkins this happens in the **Build golden image** stage, only when `BUILD_IMAGE=true`, and the version comes from the `IMAGE_VERSION` parameter.

**Why versions matter:** the same version number is used in the image name, the SBOM name and the Terraform variable. "Which packages are on vm-a?" always has one answer: look at the SBOM with the same version.

## Errors we hit

| Symptom | Cause | Fix |
|---|---|---|
| Stuck on "Waiting for SSH" for 30 minutes | VM had crashed: "CPU does not support x86-64-v2". Packer's default CPU model is too old for EL10 | `cpu_model = "host"` in `alma10.pkr.hcl`. Tip: the build log prints a VNC address; `remote-viewer vnc://127.0.0.1:59xx` shows the VM screen |
| "output directory already exists" | Old build output still there | Copy the image to the pool, then `rm -rf output-alma10-v<version>` |
| Checksum errors / multi-line string error | A file name was pasted into `iso_checksum` | Value must be `sha256:<hash only>` |
| Kickstart changes ignored | Edited `02-kickstart/ks.cfg` | Edit `03-packer/http/ks.cfg` |
| Packer fails while VMs are running (8 GB laptop) | Not enough RAM | The pipeline destroys old VMs first; by hand, shut VMs down before `packer build` |
