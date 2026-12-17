variable "ansible_password_hash" { 
  description = "SHA-512 for the ansible user. Supplied via TF_VAR_ env var, never commited."
  type        = string
  sensitive   = true
}
