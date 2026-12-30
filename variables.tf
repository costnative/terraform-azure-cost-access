variable "federated_subject" {
  description = "The identity Costnative signs in with, which the application's federated credential trusts: the subject of your organization's costnative_provider_trust_identity resource with provider_key = \"azure\". It holds nothing secret."
  type        = string

  # Costnative's identity is a Google service account, whose tokens name it by its numeric ID.
  validation {
    condition     = can(regex("^[0-9]+$", var.federated_subject))
    error_message = "Must be the subject Costnative gives your organization, digits only."
  }
}

variable "name" {
  description = "Display name of the Microsoft Entra application registration Costnative authenticates as. The apply refuses a name the tenant already has, so a second connection in one tenant needs another."
  type        = string
  default     = "costnative"
  nullable    = false

  validation {
    condition     = length(trimspace(var.name)) > 0
    error_message = "Must not be empty."
  }
}

variable "grant_carbon" {
  description = <<-EOT
    Also assign "Carbon Optimization Reader", what Microsoft documents for reading a subscription's
    carbon emissions, beside "Cost Management Reader", which the module always assigns and which is
    what Microsoft documents for reading cost data. Without it the carbon footprint report stays
    empty for these subscriptions.
  EOT
  type        = bool
  default     = true
  nullable    = false
}

variable "grant_commitments" {
  description = <<-EOT
    Also assign "Reservations Reader" at /providers/Microsoft.Capacity and "Savings plan Reader" at
    /providers/Microsoft.BillingBenefits, so Costnative lists the tenant's reservations and savings
    plans under Commitments. Both are read-only, and they read every reservation and savings plan in
    the tenant, not only the connected subscriptions'.

    Only a User Access Administrator at the tenant root can assign roles at these scopes: a Global
    Administrator who has elevated access (in the Azure portal, only Global Administrators can assign
    them). Apply with that access, or leave this false and Costnative lists no Azure reservations or
    savings plans for this connection.
  EOT
  type        = bool
  default     = false
  nullable    = false
}

variable "grant_idle_resources" {
  description = <<-EOT
    Also define the custom role "Costnative Idle Resource Reader", with only
    Microsoft.Compute/disks/read, Microsoft.Compute/snapshots/read,
    Microsoft.Compute/virtualMachines/read, Microsoft.Network/loadBalancers/read,
    Microsoft.Network/publicIPAddresses/read and Microsoft.Web/serverfarms/read, and assign it on
    every subscription and management group the connection names, so Costnative finds
    disks and public IP addresses attached to nothing, disks of virtual machines switched off for a
    month, virtual machines that are stopped but still billed, load balancers without a backend, App
    Service plans without an app and old disk snapshots. The virtual machine action also lets the
    role see each machine's network interfaces, administrator user name and user data, which
    Costnative neither uses nor stores. The role reads no other resource, and it can change none.
    Needs permission to create a custom role at those scopes, such as Owner or User Access
    Administrator.
  EOT
  type        = bool
  default     = false
  nullable    = false
}

variable "subscription_ids" {
  description = <<-EOT
    Subscriptions to connect, in one tenant. Costnative finds every subscription the service
    principal can read when you connect and on each daily health check, so a subscription added here
    later is picked up without reconnecting. Give at least one subscription or management group.
  EOT
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    # Azure writes a subscription ID in lower case, so an upper-case or braced one would read as
    # another key for the same scope and assign its roles twice.
    condition     = alltrue([for id in var.subscription_ids : can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))])
    error_message = "Each must be a canonical lower-case GUID, e.g. 00000000-0000-0000-0000-000000000000."
  }

  validation {
    condition     = length(var.subscription_ids) + length(var.management_group_ids) > 0
    error_message = "Name at least one subscription in subscription_ids or one management group in management_group_ids: a connection without either reads nothing."
  }
}

variable "management_group_ids" {
  description = <<-EOT
    Management groups to assign the roles on, so every subscription under them, now
    and later, inherits the roles and one connection collects them all. Each is the group's ID
    (its name), not its resource ID; the tenant root group's ID is the tenant ID. Assigning at a
    management group needs Owner or User Access Administrator on it.
  EOT
  type        = set(string)
  default     = []
  nullable    = false

  # Azure's naming rule for Microsoft.Management/managementGroups.
  validation {
    condition     = alltrue([for id in var.management_group_ids : can(regex("^[A-Za-z0-9]([A-Za-z0-9_().-]{0,88}[A-Za-z0-9_()-])?$", id))])
    error_message = "Each must be a management group ID: 1 to 90 letters, digits, '-', '_', '.', '(' and ')', starting with a letter or digit and not ending with '.'."
  }
}

variable "owners" {
  description = <<-EOT
    Object IDs of the directory principals that own the application and service principal.
    Defaults to the principal running Terraform, so the registration is never left ownerless.
  EOT
  type        = list(string)
  default     = []
  nullable    = false
}

variable "application_tags" {
  description = "Directory tags applied to the application and service principal. Microsoft Entra tags are plain strings, not the key and value pairs of Azure resources."
  type        = list(string)
  default     = []
  nullable    = false
}
