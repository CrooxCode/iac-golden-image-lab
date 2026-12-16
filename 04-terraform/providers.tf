terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt" # community plugin that lets Terraform talk to libvirt
      version = "~> 0.8.3"          # pin it: 0.9 rewrote the syntax, so 0.8.x matches most tutorials
    }
    local = {
      source  = "hashicorp/local" # writes files on your PC (The Ansible invertory)
      version = "~> 2.5"
    }
  }
  backend "local" {
    path = "/var/lib/terraform-state/lab/terraform.tfstate"
  }
}

provider "libvirt" {
  uri = "qemu:///system" # same connection virsh/virt-manager use for system VMs
}
