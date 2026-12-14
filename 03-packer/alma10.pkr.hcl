source "qemu" "alma10" {
  # --- what to boot ---
  iso_url      = var.iso_path
  iso_checksum = var.iso_checksum
  qemu_binary  = "/usr/libexec/qemu-kvm" # on EL, QEMU lives here, not in PATH
  accelerator  = "kvm"
  cpu_model    = "host" # pass the real CPU through, like --cpu host-passthrough
  machine_type = "q35"
  cpus         = 2
  memory       = 2048
  headless     = true # no window; Packer prints a VNC port if you want to watch

  # --- UEFI, like ks-test ---
  efi_boot          = true
  efi_firmware_code = "/usr/share/edk2/ovmf/OVMF_CODE.fd"
  efi_firmware_vars = "/usr/share/edk2/ovmf/OVMF_VARS.fd"

  # --- the disk it produces ---
  disk_size        = "30G"
  format           = "qcow2"
  output_directory = "output-alma10-v${var.version}"
  vm_name          = "alma10-golden-v${var.version}.qcow2"

  # --- hand it the kickstart (replaces you typing at the installer) ---
  http_directory = "http" # Packer serves ks.cfg from here
  boot_wait      = "5s"
  boot_command = [
    "<up>e<wait><down><down><end>", # pick "Install", edit its boot line
    " inst.text inst.ks=http://{{ .HTTPIP }}:{{ .HTTPPort }}/ks.cfg",
    "<leftCtrlOn>x<leftCtrlOff>" # Ctrl+X = boot with the edited line
  ]

  # --- how Packer knows the install is done ---
  communicator         = "ssh"
  ssh_username         = "ansible"
  ssh_private_key_file = var.ssh_key
  ssh_timeout          = "40m"
  shutdown_command     = "sudo shutdown -P now"
}

build {
  sources = ["source.qemu.alma10"]

  # replaces virt-sysprep: wipe per-machine identity, keep ansible's key
  provisioner "shell" {
    inline = [
      "sudo truncate -s 0 /etc/machine-id",
      "sudo rm -f /etc/ssh/ssh_host_*",
      "sudo dnf clean all",
      "sudo rm -rf /var/log/anaconda /tmp/*"
    ]
  }
}
