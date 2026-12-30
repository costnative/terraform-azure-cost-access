mock_provider "azuread" {
  mock_data "azuread_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-0000000000a1"
      tenant_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }

  mock_resource "azuread_application" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-0000000000b1"
      client_id = "00000000-0000-0000-0000-0000000000c1"
    }
  }

  mock_resource "azuread_service_principal" {
    defaults = {
      id        = "/servicePrincipals/00000000-0000-0000-0000-0000000000e1"
      object_id = "00000000-0000-0000-0000-0000000000e1"
    }
  }
}

mock_provider "azurerm" {
  mock_data "azurerm_subscription" {
    defaults = {
      id        = "/subscriptions/00000000-0000-0000-0000-000000000001"
      tenant_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }

  mock_data "azurerm_management_group" {
    defaults = {
      id               = "/providers/Microsoft.Management/managementGroups/mg-mock"
      tenant_scoped_id = "/tenants/00000000-0000-0000-0000-0000000000d1/providers/Microsoft.Management/managementGroups/mg-mock"
    }
  }
}

variables {
  subscription_ids  = ["00000000-0000-0000-0000-000000000001"]
  federated_subject = "104729000000000001"
}

run "the_idle_resource_role_is_off_by_default" {
  command = plan

  assert {
    condition     = length(azurerm_role_definition.idle_resources) == 0 && length(azurerm_role_assignment.idle_resources) == 0
    error_message = "Without grant_idle_resources the module must define and assign no custom role."
  }
}

run "grant_idle_resources_defines_and_assigns_the_role_at_every_scope_of_the_default_roles" {
  command = apply

  variables {
    grant_idle_resources = true
    subscription_ids     = ["00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000002"]
    management_group_ids = ["mg-shop"]
  }

  assert {
    condition = sort(keys(azurerm_role_definition.idle_resources)) == tolist([
      "00000000-0000-0000-0000-000000000001",
      "00000000-0000-0000-0000-000000000002",
      "mg-shop",
    ])
    error_message = "grant_idle_resources must define the role at each subscription and each management group, and nowhere else."
  }

  assert {
    condition = alltrue([
      for key, definition in azurerm_role_definition.idle_resources :
      definition.name == "Costnative Idle Resource Reader (${key}, 00000000-0000-0000-0000-0000000000c1)" && definition.assignable_scopes == tolist([definition.scope])
    ])
    error_message = "Each definition must carry its scope's key and the module's application in its name, since a custom role's name is unique in the tenant and two connections can reach one subscription, and be assignable at its own scope alone."
  }

  assert {
    condition = alltrue([
      for definition in azurerm_role_definition.idle_resources :
      length(definition.permissions) == 1 &&
      definition.permissions[0].actions == tolist([
        "Microsoft.Compute/disks/read",
        "Microsoft.Compute/snapshots/read",
        "Microsoft.Compute/virtualMachines/read",
        "Microsoft.Network/loadBalancers/read",
        "Microsoft.Network/publicIPAddresses/read",
        "Microsoft.Web/serverfarms/read",
      ]) &&
      length(coalesce(definition.permissions[0].not_actions, [])) == 0 &&
      length(coalesce(definition.permissions[0].data_actions, [])) == 0
    ])
    error_message = "The role must grant reading disks, disk snapshots, virtual machines, load balancers, public IP addresses and App Service plans, and nothing else."
  }

  assert {
    condition = alltrue([
      for key, assignment in azurerm_role_assignment.idle_resources :
      assignment.scope == azurerm_role_definition.idle_resources[key].scope &&
      assignment.role_definition_id == azurerm_role_definition.idle_resources[key].role_definition_resource_id &&
      assignment.principal_id == "00000000-0000-0000-0000-0000000000e1" && assignment.principal_type == "ServicePrincipal"
    ]) && length(azurerm_role_assignment.idle_resources) == 3
    error_message = "Each definition must be assigned at its own scope to Costnative's service principal alone."
  }

  assert {
    condition     = output.assigned_roles == tolist(["Carbon Optimization Reader", "Cost Management Reader"])
    error_message = "grant_idle_resources must not change the built-in roles assigned."
  }
}
