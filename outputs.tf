output "repositories" {
  description = "The managed repositories, by name."
  value       = module.repositories
}

# Without an organization this is an error, see var.repositories.
check "organization_has_repositories" {
  assert {
    condition     = length(var.repositories) > 0 || !local.manage_organization
    error_message = "No repositories are set. If ${var.owner} has repositories in state, applying this ARCHIVES them, or deletes them if they were applied with archive_on_destroy = false."
  }
}

output "organization" {
  description = "The managed organization, or null if var.organization is not set."
  value       = one(module.organization)
}

output "environments" {
  description = "The managed environments, by repository/environment."
  value       = module.environments
}
