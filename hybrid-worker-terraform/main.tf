data "azurerm_resource_group" "rg" {
  name = var.resource_group_name
}

#
# Network
#

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-hybrid-worker"
  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  address_space = [
    "10.20.0.0/16"
  ]

}


resource "azurerm_subnet" "subnet" {
  name                 = "worker-subnet"
  resource_group_name  = data.azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name

  address_prefixes = [
    "10.20.1.0/24"
  ]
}


resource "azurerm_network_interface" "nic" {
  name                = "${var.vm_name}-nic"
  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
  }
}


#
# Hybrid Worker VM
#

resource "azurerm_windows_virtual_machine" "worker" {

  name                = var.vm_name
  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  size = "Standard_D2s_v5"

  admin_username = var.admin_username
  admin_password = var.admin_password

  network_interface_ids = [
    azurerm_network_interface.nic.id
  ]

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter"
    version   = "latest"
  }
}

#install power shell 7 


/*resource "azurerm_virtual_machine_extension" "install_powershell7" {
  name               = "InstallPowerShell7"
  virtual_machine_id = azurerm_windows_virtual_machine.worker.id

  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"

  settings = jsonencode({
    fileUris = [
      "https://targetrehydstorage219.blob.core.windows.net/scripts/install-powershell7.ps1"
    ]
  })

  protected_settings = jsonencode({
    commandToExecute = "powershell.exe -ExecutionPolicy Bypass -File install-powershell7.ps1"

    managedIdentity = {}
  })
} */

#
# Install AzCopy + Az Modules
#

resource "azurerm_virtual_machine_extension" "bootstrap" {
  name               = "bootstrap-hybrid-worker"
  virtual_machine_id = azurerm_windows_virtual_machine.worker.id

  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"

  settings = jsonencode({
    fileUris = [
      "https://targetrehydstorage219.blob.core.windows.net/scripts/bootstrap-hybrid-worker.ps1"
    ]
  })

  protected_settings = jsonencode({
    commandToExecute = "powershell.exe -ExecutionPolicy Bypass -File bootstrap-hybrid-worker.ps1"

    managedIdentity = {}
  })
}




#
# Key Vault lookup
#

data "azurerm_key_vault" "kv" {

  name                = var.keyvault_name
  resource_group_name = data.azurerm_resource_group.rg.name

}


#
# VM Identity -> Key Vault
#

resource "azurerm_role_assignment" "kv_access" {

  scope                = data.azurerm_key_vault.kv.id
  role_definition_name = "Key Vault Secrets User"

  principal_id = azurerm_windows_virtual_machine.worker.identity[0].principal_id

}


#
# Destination Storage
#

data "azurerm_storage_account" "destination" {

  name                = var.destination_storage_account
  resource_group_name = data.azurerm_resource_group.rg.name

}


resource "azurerm_role_assignment" "destination_blob" {

  scope                = data.azurerm_storage_account.destination.id
  role_definition_name = "Storage Blob Data Contributor"

  principal_id = azurerm_windows_virtual_machine.worker.identity[0].principal_id

}
