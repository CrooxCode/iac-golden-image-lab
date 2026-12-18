variable "ansible_password_hash" {
  description = "SHA-512 for the ansible user. Supplied via TF_VAR_ env var, never commited."
  type        = string
  sensitive   = true
}
variable "image_version" {
  description = "Golden image version built by Packer (matches 03-packer/variables.pkr.hcl)"
  type        = string
  default     = "0.3"
}
