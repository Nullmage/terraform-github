output "repositories" {
  description = "The managed repositories, by name."
  value = {
    for name, repository in module.repositories : name => {
      full_name                 = repository.full_name
      html_url                  = repository.html_url
      default_branch_ruleset_id = repository.default_branch_ruleset_id
    }
  }

  # Without files, every repository in state would be archived.
  precondition {
    condition     = length(local.repository_files) > 0
    error_message = "No repository files (*.yml) found in ${var.repositories_path}/."
  }

  precondition {
    condition     = length(local.unknown_repository_settings) == 0
    error_message = "Unknown settings in ${var.repositories_path}/: ${join(", ", local.unknown_repository_settings)}."
  }
}
