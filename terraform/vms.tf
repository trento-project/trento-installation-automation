# SPDX-FileCopyrightText: SUSE LLC
# SPDX-License-Identifier: GPL-3.0-or-later

resource "azurerm_public_ip" "pip" {
  for_each            = local.virtual_machines
  name                = "${each.value.name}-pip"
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name
  allocation_method   = "Static"
  domain_name_label   = each.value.name
  tags                = local.common_tags
  lifecycle {
    ignore_changes = [
      tags,
    ]
  }
}

resource "azurerm_network_interface" "nic" {
  for_each            = local.virtual_machines
  name                = "${each.value.name}-nic"
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name
  tags                = local.common_tags
  lifecycle {
    ignore_changes = [
      tags,
    ]
  }

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip[each.key].id
  }
}

resource "azurerm_network_interface_security_group_association" "nic_nsg_assoc" {
  for_each                  = azurerm_network_interface.nic
  network_interface_id      = each.value.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# Sized to the Trento Server minimum hardware requirements: 2 CPU cores, 4 GB RAM, 64 GB storage
# https://www.trento-project.io/docs/user-guide/trento-requirements.html
resource "azurerm_linux_virtual_machine" "vm" {
  for_each              = local.virtual_machines
  name                  = each.value.name
  resource_group_name   = data.azurerm_resource_group.rg.name
  location              = data.azurerm_resource_group.rg.location
  size                  = "Standard_F2s_v2"
  admin_username        = var.ssh_user
  network_interface_ids = [azurerm_network_interface.nic[each.key].id]
  tags                  = local.common_tags

  # Ensure NIC-NSG association is created before VM and destroyed after VM
  depends_on = [azurerm_network_interface_security_group_association.nic_nsg_assoc]

  lifecycle {
    ignore_changes = [
      tags,
    ]
  }

  # SSH key for VM access
  admin_ssh_key {
    username   = var.ssh_user
    public_key = var.ssh_public_key_content
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = each.value.image_publisher
    offer     = each.value.image_offer
    sku       = "gen2"
    version   = "latest"
  }

  dynamic "plan" {
    for_each = each.value.image_requires_plan ? [1] : []
    content {
      publisher = each.value.image_publisher
      product   = each.value.image_offer
      name      = "gen2"
    }
  }

  secure_boot_enabled = true
  vtpm_enabled        = true
}

resource "null_resource" "wait_for_ssh" {
  for_each = azurerm_linux_virtual_machine.vm

  connection {
    type        = "ssh"
    host        = azurerm_public_ip.pip[each.key].fqdn
    user        = var.ssh_user
    private_key = var.ssh_private_key_content
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      # remote-exec only reports the status of the last inline command.
      "set -e",
      "echo 'SSH is ready on ${each.value.name}'",
      # SLES 16 boots without /etc/resolv.conf when the Azure datasource of
      # cloud-init fails to obtain its DHCP lease.
      "timeout 120 sh -c 'until getent hosts scc.suse.com >/dev/null; do sleep 5; done' || echo 'nameserver ${local.azure_dns_resolver}' | sudo tee /etc/resolv.conf >/dev/null",
      "getent hosts scc.suse.com >/dev/null",
      "echo 'DNS is ready on ${each.value.name}'",
    ]
  }

  depends_on = [azurerm_linux_virtual_machine.vm]
}
