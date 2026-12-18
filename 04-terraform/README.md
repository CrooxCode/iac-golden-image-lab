# 04-terraform: create the VMs and the inventory

## What this folder is for

**Terraform** describes the VMs in code and makes reality match it. From the golden image it creates **2 headless UEFI VMs (vm-a, vm-b), each with 3 disks** (OS disk + 2 data disks), gives each a **cloud-init** disk, and writes the **Ansible inventory** from what it created. `terraform destroy` removes all of it.

## Key files

| File | What it does |
|---|---|
| `providers.tf` | Uses the `dmacvicar/libvirt` provider on `qemu:///system`, plus `hashicorp/local`. Also the **state backend**: `/var/lib/terraform-state/lab/terraform.tfstate` |
| `main.tf` | Volumes (thin copies of the golden image + data disks), cloud-init disks, the two VMs (q35, UEFI firmware, `host-passthrough` CPU), outputs (IPs), and the inventory file |
| `variables.tf` | `image_version` (which golden image to use) and `ansible_password_hash` (marked `sensitive`, value never in Git) |
| `templates/cloud_init.yml.tftpl` | Per-VM first-boot settings: hostname, `ansible` SSH key, password hash via `chpasswd` |
| `templates/inventory.yml.tftpl` | Turns Terraform's IP outputs into `06-ansible/inventory/hosts.yml` |
| `templates/cdrom-sata.xsl` | Small XML patch that puts the cloud-init CD on a SATA bus (see errors) |
| `ansible_ssh.pub` | **Public** key put on the VMs. Safe to commit; the private key is a Jenkins credential |

## Why state lives outside the repo

Terraform's **state** is its memory of what it created. If it is lost, Terraform cannot destroy the old VMs. It is kept in `/var/lib/terraform-state/lab/`, **not** in the Jenkins workspace (which gets wiped) and **not** in Git (it can contain sensitive values).

## Why the inventory is generated

If you type IPs into an inventory by hand, it is wrong as soon as a VM gets a new DHCP address. Generating it from Terraform outputs means Ansible always talks to the VMs that actually exist.

## Run it by hand

```bash
cd 04-terraform
export TF_VAR_ansible_password_hash="$(openssl passwd -6)"   # type a password; only the hash is used
terraform init
terraform fmt -check && terraform validate
terraform plan  -var image_version=<version>
terraform apply -var image_version=<version>
terraform output          # VM IPs
terraform destroy         # removes VMs, disks and cloud-init disks
```

In Jenkins the hash comes from the `tf-ansible-pw-hash` credential instead of `openssl`.

## Errors we hit

| Symptom | Cause | Fix |
|---|---|---|
| `cloud-init status` says disabled, "No ds found" | Default machine type (i440fx) put the cloud-init CD on IDE, which EL10 does not see | `machine = "q35"` + `cdrom-sata.xsl` to move the CD to SATA |
| "error while changing the cloudinit volume: target hdd doesn't exist" | libvirt cannot swap the cloud-init disk on an existing VM | `terraform destroy` then `apply` (the pipeline always does this) |
| "addresses is empty list" | VM had no DHCP lease yet when Terraform read its IP | `wait_for_lease = true`; on a busy 8 GB host rerun the pipeline with `BUILD_IMAGE=false` |
| Whole cloud-init user-data ignored ("degraded done") | Password hash variable contained a newline and extra text | Check `echo "$TF_VAR_ansible_password_hash"` is one line starting `$6$` |
| Password not set for `ansible` | User already exists from Kickstart; cloud-init `users:` skips existing users | Use top-level `chpasswd:` in the template |
| `ansible.cfg` inventory not found | Inline `# comment` after the path | Put comments on their own line |
