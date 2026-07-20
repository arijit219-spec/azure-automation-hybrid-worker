variable "subscription_id" {

  type    = string
  default = "f372dab9-307c-4546-9124-2919fa2d1ad0"

}


variable "location" {

  default = "centralindia"

}


variable "resource_group_name" {

  default = "adf-rehydration-demo-rg"

}


variable "vm_name" {

  default = "vm-hydworker01"

}


variable "admin_username" {

  default = "azureadmin"

}


variable "admin_password" {
  sensitive = true
  type      = string
}


# Existing Key Vault

variable "keyvault_name" {

  default = "kv-adf-rehydration"

}


# Destination storage account

variable "destination_storage_account" {

  type    = string
  default = "targetrehydstorage219"

}


# Source storage account

variable "source_storage_account" {

  default = "crossarchivestorage219"

}
