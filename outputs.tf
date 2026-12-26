output "repositories" {
  description = "The managed repositories, by name."
  value       = module.repositories

  # Without files, every repository in state would be archived. An organization may
  # have no managed repositories, so there it is only a warning, see below.
  precondition {
    condition     = length(local.repository_files) > 0 || local.manage_organization
    error_message = "No repository files (*.yml) found in ${local.repositories_path}/."
  }
}

check "organization_has_repository_files" {
  assert {
    condition     = length(local.repository_files) > 0 || !local.manage_organization
    error_message = "No repository files (*.yml) found in ${local.repositories_path}/. If ${local.owner} has repositories in state, applying this ARCHIVES them, or deletes them if they were applied with archive_on_destroy: false."
  }
}

output "organization" {
  description = "The managed organization, or null if there is no organization file."
  value       = one(module.organization)
}
