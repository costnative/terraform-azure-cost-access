# In your own configuration, read the subject from the costnative_provider_trust_identity resource instead of a
# variable (see the module README).
module "costnative" {
  source = "../.."

  federated_subject = var.federated_subject
  subscription_ids  = [var.subscription_id]
  grant_commitments = var.grant_commitments
}

output "credentials" {
  value = module.costnative.credentials
}

output "connection_json" {
  value = module.costnative.connection_json
}
