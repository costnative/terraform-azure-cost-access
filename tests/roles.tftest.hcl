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
}

variables {
  subscription_ids  = ["00000000-0000-0000-0000-000000000001"]
  federated_subject = "104729000000000001"
}

run "the_default_roles_read_cost_and_carbon_at_the_subscription" {
  command = apply

  assert {
    condition     = output.assigned_roles == tolist(["Carbon Optimization Reader", "Cost Management Reader"])
    error_message = "The default must assign exactly Cost Management Reader and Carbon Optimization Reader."
  }

  assert {
    condition = alltrue([
      for assignment in azurerm_role_assignment.subscriptions :
      assignment.scope == "/subscriptions/00000000-0000-0000-0000-000000000001"
    ])
    error_message = "Every role must be assigned at the subscription, not wider."
  }
}

run "grant_carbon_false_leaves_the_cost_role_alone" {
  command = apply

  variables {
    grant_carbon = false
  }

  assert {
    condition     = output.assigned_roles == tolist(["Cost Management Reader"])
    error_message = "Without grant_carbon the module must still assign Cost Management Reader, and nothing else."
  }

  assert {
    condition     = jsonencode(keys(azurerm_role_assignment.subscriptions)) == jsonencode(["00000000-0000-0000-0000-000000000001/Cost Management Reader"])
    error_message = "assigned_roles must say what is assigned."
  }
}
