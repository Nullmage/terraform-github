output "full_name" {
  description = "owner/name of the configured repository."
  value       = github_repository.this.full_name
}

output "html_url" {
  description = "Web URL of the repository."
  value       = github_repository.this.html_url
}

output "default_branch_ruleset_id" {
  description = "ID of the 'Protect main' ruleset, or null if protect_default_branch is off."
  value       = one(github_repository_ruleset.protect_main[*].ruleset_id)
}
