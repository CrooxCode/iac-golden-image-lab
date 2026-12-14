packer {
  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu" # the plugin that drives QEMU/KVM
      version = ">= 1.1.0"
    }
  }
}
