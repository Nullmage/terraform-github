output "repositories" {
  description = "The managed repositories, by name."
  value       = module.repositories

  # Without any, every repository in state would be archived. An organization may
  # have no managed repositories, so there it is only a warning, see below.
  precondition {
    condition     = length(var.repositories) > 0 || local.manage_organization
    error_message = "No repositories are set for ${var.owner}."
  }
}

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
