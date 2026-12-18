variable "iso_path" {
  type    = string
  default = "/home/libvirt/isos/AlmaLinux-10-latest-x86_64-minimal.iso"
  # fixed shared path: readable by both creez and the jenkins user
}
variable "iso_checksum" {
  type    = string
  default = "sha256:3fa350594c8b3d8200b5bb4c7bda23a8e05607ea482a06f9cc862f6f477c4965"
}
variable "ssh_key" {
  type    = string
  default = "${env("HOME")}/.ssh/id_ed25519"
}
variable "version" {
  type    = string
  default = "0.4" # bump this for each new golden image
}
