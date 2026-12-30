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

run "a_hex_subscription_id_and_a_display_name_with_spaces_are_accepted" {
  command = plan

  variables {
    subscription_ids = ["0a1b2c3d-4e5f-6a7b-8c9d-0e1f2a3b4c5d"]
    name             = "Acme Costnative"
  }

  assert {
    condition = alltrue([
      azuread_application.costnative.display_name == "Acme Costnative",
      length(azurerm_role_assignment.subscriptions) == 2,
    ])
    error_message = "A lower-case GUID with hex letters and a non-blank display name must be accepted as given."
  }
}

run "the_application_is_named_costnative_and_carries_no_tag_by_default" {
  command = plan

  assert {
    condition     = azuread_application.costnative.display_name == "costnative" && length(azuread_application.costnative.tags) == 0
    error_message = "The application must be called costnative and carry no directory tag the caller did not give."
  }
}

run "application_tags_reach_the_application_and_its_principal" {
  command = plan

  variables {
    application_tags = ["finops"]
  }

  assert {
    condition     = azuread_application.costnative.tags == toset(["finops"]) && azuread_service_principal.costnative.tags == toset(["finops"])
    error_message = "application_tags must be the tags of both directory objects."
  }
}

run "an_upper_case_subscription_id_is_refused" {
  command = plan

  variables {
    subscription_ids = ["0000000A-0000-0000-0000-000000000001"]
  }

  expect_failures = [var.subscription_ids]
}

run "a_braced_subscription_id_is_refused" {
  command = plan

  variables {
    subscription_ids = ["{00000000-0000-0000-0000-000000000001}"]
  }

  expect_failures = [var.subscription_ids]
}

run "a_blank_name_is_refused" {
  command = plan

  variables {
    name = "   "
  }

  expect_failures = [var.name]
}

# A switch, a list or a set refuses null, so null falls back to the default.
run "null_switches_and_lists_take_their_defaults" {
  command = plan

  variables {
    management_group_ids = null
    grant_carbon         = null
    grant_commitments    = null
    grant_idle_resources = null
    owners               = null
    application_tags     = null
  }

  assert {
    condition = alltrue([
      length(azurerm_role_assignment.subscriptions) == 2,
      length(azurerm_role_assignment.management_groups) == 0,
      length(azurerm_role_assignment.commitments) == 0,
      length(azurerm_role_definition.idle_resources) == 0,
    ])
    error_message = "A null input must read as its default."
  }
}
