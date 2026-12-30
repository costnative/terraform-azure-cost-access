variable "federated_subject" {
  description = "The identity Costnative signs in with, which holds nothing secret. In Costnative, open Settings, Integrations, Azure, Connect, Other ways to connect, Add service principal."
  type        = string
}

variable "subscription_id" {
  description = "Any subscription in the tenant, which the azurerm provider signs in against. Naming it here connects nothing."
  type        = string
}

variable "subscription_ids" {
  description = "Subscriptions to connect that none of the management groups holds."
  type        = set(string)
  default     = []
}

variable "management_group_ids" {
  description = "Management groups whose subscriptions to connect. Assigning there needs Owner or User Access Administrator on each."
  type        = set(string)
}
