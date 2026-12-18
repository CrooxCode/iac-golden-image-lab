# 02-kickstart: the unattended install answers

## What this folder is for

A **Kickstart file** (`ks.cfg`) answers every question the AlmaLinux installer would normally ask on screen: language, disk layout, packages, users. With it, the install runs with nobody at the keyboard. That is what lets Packer (next folder) build the image automatically.

> **Important:** Packer does **not** read this copy. It serves `03-packer/http/ks.cfg`.
> This folder is the original from the learning lab (Lab 2.2/2.3), kept as a reference. If you change the install, change `03-packer/http/ks.cfg`. (Merging the two into one file is on the "next steps" list.)

## Key parts of ks.cfg

| Part | What it does | Why |
|---|---|---|
| `url` + `repo` lines | Install packages from an AlmaLinux mirror over the network | The minimal ISO does not contain `cloud-init`, `cloud-utils-growpart` or `qemu-guest-agent` (they are in AppStream) |
| `part /boot/efi` + `bootloader` | UEFI boot | The brief requires UEFI |
| `volgroup` + `logvol` lines | LVM with **separate** `/home`, `/var`, `/var/tmp`, `/var/log`, `/var/log/audit`, each with `nodev`/`nosuid`/`noexec` where CIS asks for it | CIS wants these on their own partitions, so a full log disk cannot fill `/`, and options like `noexec` stop programs running from those places. This cannot be fixed later by Ansible without reinstalling, so it must be right in the image |
| `/tmp` | Left as the systemd tmpfs (`nosuid,nodev`, no `noexec`) | Lockdown adds `noexec` later. This gives a visible "before/after" for CIS rule 1.1.2.1.4 |
| `rootpw --lock` | Root cannot log in with a password | Nobody should log in as root |
| `user --name=ansible --groups=wheel` + `%post` sudoers + SSH public key | The account Ansible uses, key-only login | Packer and Ansible need a way in. Only the **public** key is in the file |
| `%post` `dnf -y update` | Install the latest updates at build time | So the image ships with fixes that already exist (see decision 004) |

## How to check it by hand

```bash
sudo dnf install -y pykickstart
ksvalidator 03-packer/http/ks.cfg      # prints nothing if the syntax is valid
```

## Errors we hit

| Symptom | Cause | Fix |
|---|---|---|
| Installer asks "continue without packages?" | Minimal ISO lacks AppStream packages (cloud-init) | Use `url` + `repo` lines pointing to a mirror instead of `cdrom` |
| Edits to ks.cfg "did nothing" | Edited this copy; Packer serves `03-packer/http/ks.cfg` | Edit the Packer copy |
| Cannot log in at the VM console | By design: root is locked, `ansible` is key-only | Log in with `ssh ansible@<ip>` |
| Hostname is `localhost` | Golden image is generic on purpose | cloud-init sets the hostname per VM (see `04-terraform`) |
