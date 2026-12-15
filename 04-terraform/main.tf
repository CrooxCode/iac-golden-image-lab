variable "vm_names" {
  default = ["vm-a", "vm-b"]
}

locals {
  # every VM x 2 data disks -> vm-a-data1, vm-a-data2, vm-b-data1, vm-b-data2
  data_disks = toset(flatten([for vm in var.vm_names : ["${vm}-data1", "${vm}-data2"]]))
}

# OS disk: thin clone of the golden image
resource "libvirt_volume" "disk" {
  for_each         = toset(var.vm_names)
  name             = "${each.key}.qcow2"
  pool             = "lab"
  base_volume_name = "alma10-golden-v0.2.qcow2"
  base_volume_pool = "lab"
}

# Data disks: empty 5 GiB volumes
resource "libvirt_volume" "data" {
  for_each = local.data_disks
  name     = "${each.key}.qcow2"
  pool     = "lab"
  format   = "qcow2"
  size     = 5 * 1024 * 1024 * 1024
}

resource "libvirt_domain" "vm" {
  for_each = toset(var.vm_names)
  name     = each.key
  memory   = 2048
  vcpu     = 2
  firmware = "/usr/share/edk2/ovmf/OVMF_CODE.fd"
  nvram {
    file     = "/var/lib/libvirt/qemu/nvram/${each.key}_VARS.fd"
    template = "/usr/share/edk2/ovmf/OVMF_VARS.fd"
  }
  cpu { mode = "host-passthrough" }

  disk { volume_id = libvirt_volume.disk[each.key].id }            # vda = OS
  disk { volume_id = libvirt_volume.data["${each.key}-data1"].id } # vdb
  disk { volume_id = libvirt_volume.data["${each.key}-data2"].id } # vdc

  network_interface {
    network_name   = "default"
    wait_for_lease = true
  }
}

output "ips" {
  value = { for n, d in libvirt_domain.vm : n => d.network_interface[0].addresses }
}

# NEW (Part 4.3): write the Ansible inventory from the VMs' names + IPs 
resource "local_file" "inventory" {
  filename = "${path.module}/../06-ansible/inventory/hosts.yml"
  content = templatefile("${path.module}/templates/inventory.yml.tftpl", {
    vms = { for n, d in libvirt_domain.vm : n => d.network_interface[0].addresses[0] }
  })
}
