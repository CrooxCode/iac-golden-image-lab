variable "iso_path" {
  type    = string
  default = "${env("HOME")}/isos/AlmaLinux-10-latest-x86_64-minimal.iso"
  # env("HOME") = your home folder on WHATEVER machine runs it (/home/croox here, something else at home)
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
  default = "0.3" # bump this for each new golden image
}
