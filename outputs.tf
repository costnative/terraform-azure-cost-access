# The credential field names are the contract Costnative validates against: the credential fields
# it requires of an Azure connection that signs in with a federated credential. Renaming one here
# breaks every connection made with this module, and Costnative's own build checks it. None of them
# authenticates: access comes from the application's trust in Costnative's identity.
locals {
  credentials = {
    tenant_id = data.azuread_client_config.current.tenant_id
    client_id = azuread_application.costnative.client_id
  }

  # How the connection signs in: with the token the application trusts, and no secret.
  authentication_method = "federated"

  # Costnative takes no setting this module knows a value for.
  settings = {}
}

# Outputs a connection reads wait for every grant, so a costnative_connection reading one is made only
# once Costnative can sign in and read what it names.
output "credentials" {
  description = "Credential fields for costnative_connection."
  value       = local.credentials

  depends_on = [
    azuread_application_federated_identity_credential.costnative,
    azurerm_role_assignment.subscriptions,
    azurerm_role_assignment.management_groups,
    azurerm_role_assignment.commitments,
    azurerm_role_assignment.idle_resources,
  ]
}

output "settings" {
  description = "Settings for costnative_connection: empty, since an Azure connection needs none."
  value       = local.settings

  depends_on = [
    azuread_application_federated_identity_credential.costnative,
    azurerm_role_assignment.subscriptions,
    azurerm_role_assignment.management_groups,
    azurerm_role_assignment.commitments,
    azurerm_role_assignment.idle_resources,
  ]
}

output "connection_json" {
  description = "The connection's credentials and settings as JSON, to paste into Costnative or to read the values from."
  value = jsonencode({
    # The form this is pasted into reads the method as one of the credentials.
    credentials = merge(local.credentials, { authentication = local.authentication_method })
    settings    = local.settings
  })

  depends_on = [
    azuread_application_federated_identity_credential.costnative,
    azurerm_role_assignment.subscriptions,
    azurerm_role_assignment.management_groups,
    azurerm_role_assignment.commitments,
    azurerm_role_assignment.idle_resources,
  ]
}

output "authentication_method" {
  description = "How costnative_connection signs in: federated, with no secret."
  value       = local.authentication_method
}

output "tenant_id" {
  description = "Microsoft Entra tenant the application was registered in."
  value       = data.azuread_client_config.current.tenant_id
}

output "client_id" {
  description = "Application (client) ID of the registration Costnative authenticates as."
  value       = azuread_application.costnative.client_id
}

output "assigned_roles" {
  description = "Built-in roles assigned to the service principal on every subscription and management group in assignment_scopes."
  value       = sort(local.roles)
}

output "assignment_scopes" {
  description = "Resource IDs of every subscription and management group the roles are assigned on, sorted."
  value = sort(concat(
    [for subscription in data.azurerm_subscription.connected : subscription.id],
    [for group in data.azurerm_management_group.scope : group.id],
  ))
}
