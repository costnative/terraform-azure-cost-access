variable "federated_subject" {
  description = "The identity Costnative signs in with, which holds nothing secret. In Costnative, open Settings, Integrations, Azure, Connect, Other ways to connect, Add service principal."
  type        = string
}

variable "subscription_id" {
  description = "Subscription to connect to Costnative."
  type        = string
}

variable "grant_commitments" {
  description = "Also assign Reservations Reader and Savings plan Reader for the whole tenant. Needs User Access Administrator at the tenant root."
  type        = bool
  default     = false
}
