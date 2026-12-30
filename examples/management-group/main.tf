# A whole estate through one connection: the roles on single subscriptions and on management groups,
# whose subscriptions inherit them now and later.
module "costnative" {
  source = "../.."

  federated_subject    = var.federated_subject
  subscription_ids     = var.subscription_ids
  management_group_ids = var.management_group_ids
}

output "credentials" {
  value = module.costnative.credentials
}

output "connection_json" {
  value = module.costnative.connection_json
}

output "assignment_scopes" {
  value = module.costnative.assignment_scopes
}
