output "hybrid_worker_vm_name" {

  value = azurerm_windows_virtual_machine.worker.name

}


output "managed_identity_object_id" {

  value = azurerm_windows_virtual_machine.worker.identity[0].principal_id

}


output "private_ip" {

  value = azurerm_network_interface.nic.private_ip_address

}
