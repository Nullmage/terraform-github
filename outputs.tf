output "repositories" {
  description = "The managed repositories, by name."
  value       = module.repositories

  # Without files, every repository in state would be archived.
  precondition {
    condition     = length(local.repository_files) > 0
    error_message = "No repository files (*.yml) found in ${var.repositories_path}/."
  }
}
