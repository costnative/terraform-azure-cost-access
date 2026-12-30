# terraform-azurerm-cost-access

Grants [Costnative](https://costnative.com) read-only access to the cost data of the Azure
subscriptions and management groups you list, in one tenant, through one connection.

Guide: <https://docs.costnative.com/connect/azure#connect-with-terraform>.

The module registers a Microsoft Entra application, creates its service principal and a federated
credential that trusts Costnative's identity for your organization, and assigns **Cost Management
Reader** and, unless you set `grant_carbon` to `false`, **Carbon Optimization Reader** on every
subscription and management group. It creates no client secret, so there is none in Terraform state
and none to rotate. With `grant_commitments`, it also assigns **Reservations Reader** and **Savings
plan Reader** for the tenant, so Costnative lists your reservations and savings plans. With
`grant_idle_resources`, it also defines and assigns **Costnative Idle Resource Reader**, a custom
role that reads only disks, disk snapshots, virtual machines, load balancers, public IP addresses and
App Service plans, so Costnative finds the ones nothing uses.

## Requirements

- Terraform >= 1.9 or OpenTofu >= 1.12, with the providers azuread >= 3.7.0, < 4.0.0 and azurerm
  >= 4.0.0, < 6.0.0.
- Permission to register an application in the Entra tenant (Application Developer or higher) and
  to assign roles on every subscription and management group you list (Owner or User Access
  Administrator).
- For `grant_commitments` only: User Access Administrator at the tenant root, which a Global
  Administrator gets by
  [elevating access](https://learn.microsoft.com/en-us/azure/role-based-access-control/elevate-access-global-admin).
- Subscriptions on an **Enterprise Agreement** or **Microsoft Customer Agreement** billing
  account. Costnative reads cost data through the Cost Details API, which Microsoft does not offer
  on the legacy pay-as-you-go program. Costnative's **Test Connection** tells you which you have.

## Install

Terraform downloads the module and its providers from the Terraform Registry. Put the configuration of
**Quick start** in a directory of its own, with your values, and run:

```bash
terraform init
terraform apply
```

## Quick start

The `costnative_provider_trust_identity` resource of the Costnative provider gives the identity the application
trusts, and `costnative_connection` makes the connection in the same apply:

```hcl
terraform {
  required_providers {
    azuread = {
      source = "hashicorp/azuread"
    }
    azurerm = {
      source = "hashicorp/azurerm"
    }
    costnative = {
      source  = "costnative/costnative"
      version = "~> 0.1.0"
    }
  }
}

provider "azurerm" {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  features {}
}

provider "azuread" {}

provider "costnative" {}

resource "costnative_provider_trust_identity" "azure" {
  provider_key = "azure"
}

module "costnative" {
  source  = "costnative/cost-access/azurerm"
  version = "~> 0.1.0"

  federated_subject = costnative_provider_trust_identity.azure.subject
  subscription_ids  = ["00000000-0000-0000-0000-000000000000"]

  # Optional: true also lets Costnative list the tenant's reservations and savings plans. Applying
  # it needs User Access Administrator at the tenant root (see Permissions granted).
  grant_commitments = false
}

resource "costnative_connection" "azure" {
  provider_key = "azure"
  name         = "Azure"
  credentials  = module.costnative.credentials
  settings     = module.costnative.settings
}
```

Set `COSTNATIVE_TERRAFORM_TOKEN` to an organization token with `manageConnections` and
`viewConnections` before you apply. The [Costnative provider's page](https://registry.terraform.io/providers/costnative/costnative/latest/docs)
lists its other settings.

The outputs the connection reads wait for the federated credential and every role assignment, so
Costnative is asked to connect only once it can. It checks the connection with a real Cost Details
request, which proves Azure serves your cost data. A role assignment or a credential added moments
ago can take a minute or two to reach every Microsoft service, and `costnative_connection` retries for
up to ten minutes by itself.

Without the Costnative provider, leave out its blocks and give the module the subject yourself. In
Costnative, open **Settings**, **Integrations**, **Azure**, **Connect**, **Other ways to connect**,
**Add service principal**. Copy the **Subject identifier** into `federated_subject`, add this output
and read it after the apply:

```hcl
output "connection_json" {
  value = module.costnative.connection_json
}
```

```bash
terraform output -raw connection_json
```

In Costnative, open the **Connect** tab of Azure again and paste the JSON under **Paste the output here**.

If your tenant does not allow federated credentials, this module cannot connect it. Create the
service principal and a client secret yourself, assign it the roles in **Permissions granted**, and
enter them in the **Add service principal** dialog.

## Several subscriptions

One connection can collect a whole estate. List single subscriptions in `subscription_ids` and name
management groups in `management_group_ids`, whose subscriptions, including ones created later,
inherit the roles. Give at least one of either:

```hcl
provider "azurerm" {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  features {}
}

provider "azuread" {}

module "costnative" {
  source  = "costnative/cost-access/azurerm"
  version = "~> 0.1.0"

  federated_subject    = "104729000000000001"
  subscription_ids     = ["00000000-0000-0000-0000-000000000000", "11111111-1111-1111-1111-111111111111"]
  management_group_ids = ["finance"]
}
```

The `azurerm` provider signs in against one subscription of the tenant, whichever it is. When you
connect, Costnative lists every subscription the service principal can read and keeps each one that
serves cost data. It has about 90 seconds to check them, so in a large estate some are left for its daily
health check, which adds them without a new connection. A subscription another Costnative
connection already collects stays with that connection. Assigning at a management group needs
Owner or User Access Administrator on it, and the tenant root group's ID is the tenant ID.
`assignment_scopes` lists every scope the roles were assigned on.

## One tenant

The application is registered in whichever tenant the `azuread` provider authenticates against,
while the roles are assigned in each subscription's own tenant, and management groups are read
through the `azurerm` provider's tenant. When those differ, Terraform still succeeds and collection
later fails with an opaque access error, because Microsoft supports cross-tenant Cost Management only
partially. The module raises a warning at plan time when it sees that mismatch on any subscription or
management group, rather than refusing, since a deliberate cross-tenant setup can work. If you did not intend one,
point both providers at the subscriptions' tenant before applying, and connect each tenant with its
own module call.

## Inputs

| Name | Description | Type | Default |
|------|-------------|------|---------|
| `federated_subject` | The identity Costnative signs in with, which the application trusts: the `subject` of `costnative_provider_trust_identity`. Digits only, and nothing secret. | `string` | required |
| `name` | Display name of the Entra application registration. The tenant must not have one of this name yet. | `string` | `"costnative"` |
| `grant_carbon` | Also assign Carbon Optimization Reader beside Cost Management Reader, for the carbon footprint report. | `bool` | `true` |
| `grant_commitments` | Also assign Reservations Reader at `/providers/Microsoft.Capacity` and Savings plan Reader at `/providers/Microsoft.BillingBenefits`, for the tenant's reservations and savings plans. Needs User Access Administrator at the tenant root. | `bool` | `false` |
| `grant_idle_resources` | Also define the custom role Costnative Idle Resource Reader, which reads only disks, disk snapshots, virtual machines, load balancers, public IP addresses and App Service plans, and assign it on every subscription and management group, so Costnative finds the ones nothing uses. | `bool` | `false` |
| `subscription_ids` | Subscriptions to assign the roles on, in one tenant. Canonical lower-case GUIDs. Give at least one subscription or management group. | `set(string)` | `[]` |
| `management_group_ids` | Management group IDs to assign the roles on, inherited by every subscription under them. | `set(string)` | `[]` |
| `owners` | Object IDs owning the app and service principal. Defaults to the caller. | `list(string)` | `[]` |
| `application_tags` | Directory tags on the app and service principal, which are plain strings. | `list(string)` | `[]` |

## Outputs

| Name | Description |
|------|-------------|
| `credentials` | Map of `tenant_id` and `client_id`. |
| `authentication_method` | How the connection signs in, which is `"federated"`. |
| `settings` | Empty: an Azure connection needs no setting from this module. |
| `connection_json` | The connection's credentials and settings as JSON, to paste into Costnative or to read the values from. |
| `tenant_id` | Entra tenant the application lives in. |
| `client_id` | Application (client) ID. |
| `assigned_roles` | Built-in roles assigned on every scope in `assignment_scopes`. |
| `assignment_scopes` | Resource IDs of every subscription and management group the roles are assigned on. |

The credential field names are Costnative's contract. Do not rename them on the way in.

## Permissions granted

`Cost Management Reader` at each subscription in `subscription_ids` and at each management group in
`management_group_ids`: read-only access to cost and usage data. It grants no access to resource contents, configuration, or data
planes. Microsoft's role also carries `Microsoft.Support/*`, which can open and read support
requests and which Costnative never calls; at a management group it reaches every subscription
under the group.

`Carbon Optimization Reader` at the same scopes: read-only access to the subscriptions'
provider-reported carbon emissions (`Microsoft.Carbon/carbonEmissionReports/read` and `/action`),
for Costnative's carbon footprint report, and nothing else. Set
`grant_carbon` to `false` to leave it out, and that report stays empty for these subscriptions.

`Reservations Reader` at `/providers/Microsoft.Capacity` and `Savings plan Reader` at
`/providers/Microsoft.BillingBenefits`, only when `grant_commitments` is `true`: read-only access to
every reservation and savings plan in the tenant, not only the connected subscriptions', for Costnative's
**Commitments** list. Neither can buy, change or cancel one. Microsoft grants these roles only at
these tenant-level scopes, and only a User Access Administrator at the tenant root can assign them
there; in the Azure portal, only Global Administrators can. Left `false`, Costnative lists no Azure
reservations or savings plans for this connection, and everything else works as before.

`Costnative Idle Resource Reader` at each subscription in `subscription_ids` and at each management
group in `management_group_ids`, only when `grant_idle_resources` is `true`: a custom role with `Microsoft.Compute/disks/read`,
`Microsoft.Compute/snapshots/read`, `Microsoft.Compute/virtualMachines/read`,
`Microsoft.Network/loadBalancers/read`, `Microsoft.Network/publicIPAddresses/read` and
`Microsoft.Web/serverfarms/read` and nothing else, so Costnative finds disks and public IP addresses
attached to nothing, disks of virtual machines switched off for a month, virtual machines that are
stopped but still billed, load balancers without a backend, App Service plans without an app and old
disk snapshots, and suggests what to do with each. The virtual machine action also lets the role see
each machine's network interfaces, administrator user name and user data, which Costnative neither
uses nor stores. The role reads no other resource and can change none. A custom role's name is unique in the tenant, so the module defines one at each scope,
named after it and the module's application, and assigns it there; two connections that reach one
subscription each define their own. Applying it needs permission to create a custom role at those
scopes, such as Owner or User Access Administrator. Left `false`, Costnative suggests none of these,
and everything else works as before.

If cost details are refused with 403 after propagation, Microsoft may require
`Cost Management Contributor` on your agreement type. That role permits writing Cost Management
configuration (exports, budgets), so the module does not grant it. Assign it to the application
yourself, and only when Reader demonstrably fails.

## Security

- The module creates no secret. The application trusts tokens Google issues for one identity, the one
  in `federated_subject`, which Costnative holds for your organization alone.
- Removing the module with `terraform destroy` revokes Costnative's access completely.

## Versions

Versions are `v0.1.N`, and each release raises the last number. Where a release asks you to change something,
that line of its [release notes](https://github.com/costnative/terraform-azurerm-cost-access/releases) starts with `Breaking:`.

## Support

Questions, bugs, ideas and vulnerabilities all go to <https://costnative.com/contact>. Name the version you
use and the message you saw, and leave out tokens. [SECURITY.md](https://github.com/costnative/terraform-azurerm-cost-access/blob/main/SECURITY.md)
says what else a vulnerability report needs.

## Documentation for AI agents

The documentation is Markdown too. The guide to this package is
<https://docs.costnative.com/connect/azure.md>, and <https://docs.costnative.com/llms.txt> is where an
agent starts. Every guide is Markdown at its address with `.md` at the end, and
<https://docs.costnative.com/llms-full.txt> holds them all in one file to search.

## License

Apache-2.0, see [LICENSE](LICENSE).
