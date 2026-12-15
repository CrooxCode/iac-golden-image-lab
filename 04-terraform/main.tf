variable "vm_names" {
  default = ["vm-a", "vm-b"] # the 2 VMs the guide asks for; add a name = add a VM
}

resource "libvirt_volume" "disk" {
  for_each         = toset(var.vm_names) # make one disk per name
  name             = "${each.key}.qcow2"
  pool             = "lab"                      # your /home/libvirt/lab pool
  base_volume_name = "alma10-golden-v0.2.qcow2" # thin clone of the golden image (= qemu-img create -b)
  base_volume_pool = "lab"
}

resource "libvirt_domain" "vm" {
  for_each = toset(var.vm_names) # one VM per name
  name     = each.key
  memory   = 2048 # MB
  vcpu     = 2
  firmware = "/usr/share/edk2/ovmf/OVMF_CODE.fd" # boot UEFI, like --boot uefi
  nvram {
    file     = "/var/lib/libvirt/qemu/nvram/${each.key}_VARS.fd"
    template = "/usr/share/edk2/ovmf/OVMF_VARS.fd"
  }
  cpu { mode = "host-passthrough" } # avoids Friday's x86-64-v2 glibc error
  disk { volume_id = libvirt_volume.disk[each.key].id }
  network_interface {
    network_name   = "default"
    wait_for_lease = true # wait until DHCP gives an IP, so we can print it
  }
}

output "ips" { # print each VM's IP after apply
  value = { for n, d in libvirt_domain.vm : n => d.network_interface[0].addresses }
}
