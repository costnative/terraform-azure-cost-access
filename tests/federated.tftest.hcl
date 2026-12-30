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

run "the_connection_trusts_costnative_and_holds_no_secret" {
  command = apply

  assert {
    condition = (
      azuread_application_federated_identity_credential.costnative.application_id == azuread_application.costnative.id
      && azuread_application_federated_identity_credential.costnative.issuer == "https://accounts.google.com"
      && azuread_application_federated_identity_credential.costnative.subject == "104729000000000001"
      && azuread_application_federated_identity_credential.costnative.audiences == tolist(["api://AzureADTokenExchange"])
    )
    error_message = "The federated credential must trust Google's issuer, Microsoft's exchange audience and exactly the subject given, on the module's application."
  }

  # An equality with a sensitive output would fail the run, so these also hold that neither is one.
  assert {
    condition = jsonencode(output.credentials) == jsonencode({
      tenant_id = "00000000-0000-0000-0000-0000000000d1"
      client_id = "00000000-0000-0000-0000-0000000000c1"
    }) && output.authentication_method == "federated"
    error_message = "The credentials must be the tenant and the app, with no password, beside the method."
  }

  assert {
    condition     = !issensitive(output.credentials) && !issensitive(output.connection_json)
    error_message = "The credentials hold nothing secret, so a plan must be able to show them."
  }

  assert {
    condition = jsondecode(output.connection_json) == {
      credentials = {
        tenant_id      = "00000000-0000-0000-0000-0000000000d1"
        client_id      = "00000000-0000-0000-0000-0000000000c1"
        authentication = "federated"
      }
      settings = {}
    }
    error_message = "connection_json must hold the credentials and the empty settings, and nothing else."
  }

  assert {
    condition     = length(output.settings) == 0
    error_message = "An Azure connection takes no setting from the module."
  }
}

run "a_blank_subject_is_refused" {
  command = plan

  variables {
    federated_subject = " "
  }

  expect_failures = [var.federated_subject]
}

# A trust in another issuer's subject form, such as a repository's, would admit someone else.
run "a_subject_that_is_no_costnative_identity_is_refused" {
  command = plan

  variables {
    federated_subject = "repo:acme/infra:ref:refs/heads/main"
  }

  expect_failures = [var.federated_subject]
}
