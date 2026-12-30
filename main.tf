# Grants Costnative read-only access to the cost data of the Azure subscriptions and management groups
# you list, when grant_commitments is set to the tenant's reservations and savings plans, and when
# grant_idle_resources is set to the disks, disk snapshots, virtual machines, load balancers, public
# IP addresses and App Service plans at those scopes.
#
# Costnative collects through the Cost Details API
# (POST {scope}/providers/Microsoft.CostManagement/generateCostDetailsReport), which Microsoft
# offers only to Enterprise Agreement and Microsoft Customer Agreement billing accounts. A
# subscription on the legacy pay-as-you-go program cannot be connected at all, and Terraform cannot
# detect that: Costnative's own connection test is what proves it, by making the call.

data "azuread_client_config" "current" {}

data "azurerm_subscription" "connected" {
  for_each = var.subscription_ids

  subscription_id = each.key
}

data "azurerm_management_group" "scope" {
  for_each = var.management_group_ids

  name = each.key
}

locals {
  # An ownerless app registration is nobody's to rotate or delete, so the caller owns it by default.
  owners = length(var.owners) > 0 ? var.owners : [data.azuread_client_config.current.object_id]

  purpose = "Read-only Azure Cost Management access for Costnative."

  # Everything Costnative's cost and carbon reads need, assigned on every scope the connection names.
  roles = var.grant_carbon ? ["Cost Management Reader", "Carbon Optimization Reader"] : ["Cost Management Reader"]

  # Costnative signs in with tokens Google issues for the organization's own service account, and
  # Microsoft Entra accepts a federated token for this audience alone.
  federated_issuer   = "https://accounts.google.com"
  federated_audience = "api://AzureADTokenExchange"
}

# The application is registered in whichever tenant the azuread provider is pointed at, while the
# role is assigned in the subscription's own tenant. When those differ the apply still succeeds and
# collection then fails with an opaque "access denied" — Microsoft supports cross-tenant Cost
# Management only partially. Catching it at plan time is the difference between a clear message and
# a support conversation.
check "single_tenant" {
  assert {
    condition = length(local.subscriptions_in_another_tenant) == 0
    error_message = join("", [
      "Subscriptions ${join(", ", local.subscriptions_in_another_tenant)} belong to another tenant than ",
      "${data.azuread_client_config.current.tenant_id}, where the application would be registered. ",
      "Point the azuread provider at their tenant, and connect each tenant with its own module call.",
    ])
  }

  assert {
    condition = length(local.management_groups_in_another_tenant) == 0
    error_message = join("", [
      "Management groups ${join(", ", local.management_groups_in_another_tenant)} are read through the azurerm provider's tenant, ",
      "not ${data.azuread_client_config.current.tenant_id}, where the application would be registered. ",
      "Point both providers at one tenant.",
    ])
  }
}

locals {
  application_tenant = lower(data.azuread_client_config.current.tenant_id)

  subscriptions_in_another_tenant = sort([
    for id, subscription in data.azurerm_subscription.connected : id
    if lower(subscription.tenant_id) != local.application_tenant
  ])

  # The data source has no tenant_id; its tenant_scoped_id reads
  # /tenants/<tenant>/providers/Microsoft.Management/managementGroups/<name>, built from the azurerm
  # provider's tenant. A value of another shape yields "" and fails the check rather than erroring.
  management_groups_in_another_tenant = sort([
    for id, group in data.azurerm_management_group.scope : id
    if lower(try(regex("^/tenants/([^/]+)/providers/Microsoft.Management/managementGroups/", group.tenant_scoped_id)[0], "")) != local.application_tenant
  ])
}

resource "azuread_application" "costnative" {
  display_name = var.name
  description  = local.purpose
  notes        = "Managed by terraform-azurerm-cost-access. Do not edit by hand."
  owners       = local.owners
  tags         = var.application_tags

  # Single-tenant: the credential is only ever used against this directory.
  sign_in_audience = "AzureADMyOrg"

  # A second registration under the same name is how a half-finished manual setup and this module
  # end up fighting over one integration. Fail instead, and let the operator import or rename.
  prevent_duplicate_names = true
}

resource "azuread_service_principal" "costnative" {
  client_id   = azuread_application.costnative.client_id
  description = local.purpose
  notes       = "Managed by terraform-azurerm-cost-access. Do not edit by hand."
  owners      = local.owners
  tags        = var.application_tags
}

# Lets Costnative sign in as the application with a token Google issues for the organization's own
# identity, which Microsoft Entra exchanges for an access token. It holds nothing secret: the
# issuer, subject and audience are public, and only Costnative can obtain a token for the subject.
resource "azuread_application_federated_identity_credential" "costnative" {
  application_id = azuread_application.costnative.id
  display_name   = "costnative"
  description    = local.purpose
  issuer         = local.federated_issuer
  subject        = var.federated_subject
  audiences      = [local.federated_audience]
}

# The roles on each subscription, keyed <subscription>/<role>. Keys come from the inputs, never from
# data-source attributes, so they are known at plan.
resource "azurerm_role_assignment" "subscriptions" {
  for_each = { for pair in setproduct(var.subscription_ids, toset(local.roles)) : "${pair[0]}/${pair[1]}" => { scope = pair[0], role = pair[1] } }

  scope                = data.azurerm_subscription.connected[each.value.scope].id
  role_definition_name = each.value.role
  principal_id         = azuread_service_principal.costnative.object_id
  principal_type       = "ServicePrincipal"
  description          = "Read-only Azure Cost Management access for Costnative, scoped to subscription ${each.value.scope}."

  # A freshly created service principal has not replicated across Entra yet, so the ARM-side
  # existence check fails intermittently on a first apply. The principal is created above in the
  # same graph, so the check adds nothing but flakiness.
  skip_service_principal_aad_check = true
}

# The same roles on each management group, inherited by every subscription under it, keyed
# <group>/<role>.
resource "azurerm_role_assignment" "management_groups" {
  for_each = { for pair in setproduct(var.management_group_ids, toset(local.roles)) : "${pair[0]}/${pair[1]}" => { scope = pair[0], role = pair[1] } }

  scope                = data.azurerm_management_group.scope[each.value.scope].id
  role_definition_name = each.value.role
  principal_id         = azuread_service_principal.costnative.object_id
  principal_type       = "ServicePrincipal"
  description          = "Read-only Azure Cost Management access for Costnative, scoped to management group ${each.value.scope} and the subscriptions under it."

  # As above: the principal is created in the same graph.
  skip_service_principal_aad_check = true
}

locals {
  # Microsoft grants these readers only at their resource provider's tenant-level scope, never on a
  # subscription, and only a User Access Administrator at the tenant root can assign them there.
  commitment_roles = {
    "Reservations Reader" = "/providers/Microsoft.Capacity"
    "Savings plan Reader" = "/providers/Microsoft.BillingBenefits"
  }
}

# Read-only, but for the whole tenant: every reservation and savings plan in it, which Costnative
# lists under Commitments. Opt-in, because applying it needs elevated access most callers lack.
resource "azurerm_role_assignment" "commitments" {
  for_each = var.grant_commitments ? local.commitment_roles : {}

  scope                = each.value
  role_definition_name = each.key
  principal_id         = azuread_service_principal.costnative.object_id
  principal_type       = "ServicePrincipal"
  description          = "Read-only access for Costnative to this tenant's reservations and savings plans, as the application ${var.name}."

  # As above: the principal is created in the same graph.
  skip_service_principal_aad_check = true
}

locals {
  # Exactly the scopes local.roles is assigned on, keyed by the inputs so the keys are known at plan.
  idle_resource_scopes = merge(
    { for id in var.subscription_ids : id => data.azurerm_subscription.connected[id].id },
    { for id in var.management_group_ids : id => data.azurerm_management_group.scope[id].id }
  )
}

# The reads Costnative needs to find resources nothing uses, one for each type it looks at, which no
# built-in role grants without reading every resource. A custom role's name is unique in the tenant,
# so each scope defines its own, named after the scope's key and this module's application, and
# assignable there alone: two connections that both reach one subscription each define their own.
resource "azurerm_role_definition" "idle_resources" {
  for_each = var.grant_idle_resources ? local.idle_resource_scopes : {}

  name              = "Costnative Idle Resource Reader (${each.key}, ${azuread_application.costnative.client_id})"
  scope             = each.value
  description       = "Read-only access for Costnative to the disks, disk snapshots, virtual machines, load balancers, public IP addresses and App Service plans at this scope, as the application ${var.name}. The virtual machine action would also show user data, which Costnative neither requests nor stores."
  assignable_scopes = [each.value]

  permissions {
    actions = [
      "Microsoft.Compute/disks/read",
      "Microsoft.Compute/snapshots/read",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Network/loadBalancers/read",
      "Microsoft.Network/publicIPAddresses/read",
      "Microsoft.Web/serverfarms/read",
    ]
  }
}

resource "azurerm_role_assignment" "idle_resources" {
  for_each = azurerm_role_definition.idle_resources

  scope              = each.value.scope
  role_definition_id = each.value.role_definition_resource_id
  principal_id       = azuread_service_principal.costnative.object_id
  principal_type     = "ServicePrincipal"
  description        = "Read-only access for Costnative to the disks, disk snapshots, virtual machines, load balancers, public IP addresses and App Service plans at this scope. The virtual machine action would also show user data, which Costnative neither requests nor stores."

  # As above: the principal is created in the same graph.
  skip_service_principal_aad_check = true
}
