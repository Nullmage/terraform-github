output "id" {
  description = "Terraform ID of the environment: the repository and the environment's name."
  value       = github_repository_environment.this.id
}
