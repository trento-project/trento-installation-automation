# SPDX-FileCopyrightText: SUSE LLC
# SPDX-License-Identifier: GPL-3.0-or-later

data "local_file" "machines_csv_file" {
  filename = "../.machines.conf.csv"
}

locals {
  machines_list = csvdecode(tostring(data.local_file.machines_csv_file.content))

  source_virtual_machines = {
    for vm in local.machines_list :
    "trento${vm.slesVersion}sp${vm.spVersion}" => vm
  }

  virtual_machines = {
    for key, vm in local.source_virtual_machines :
    key => {
      name = "${key}${var.environment_suffix}"

      # SLES 16.1 images are Marketplace images with a plan under susellc, 16.0 and SLES 15 are under suse without one
      image_requires_plan = tonumber(vm.slesVersion) >= 16 && tonumber(vm.spVersion) >= 1
      image_publisher     = tonumber(vm.slesVersion) >= 16 && tonumber(vm.spVersion) >= 1 ? "susellc" : "suse"

      image_offer = tonumber(vm.slesVersion) >= 16 ? "sles-sap-${vm.slesVersion}-${vm.spVersion}-byos-x86-64" : "sles-sap-${vm.slesVersion}-sp${vm.spVersion}-byos"

      sp_version = vm.spVersion
    }
  }

  common_tags = {
    Owner = var.azure_owner_tag
  }

  # https://learn.microsoft.com/en-us/azure/virtual-network/what-is-ip-address-168-63-129-16
  azure_dns_resolver = "168.63.129.16"
}
