output "login" {
  description = "Login of the organization."
  value       = local.login
}

output "plan" {
  description = "GitHub plan of the organization, such as free, team or enterprise."
  value       = local.plan
}

output "team_slugs" {
  description = "Slugs of the managed teams, by name."
  value       = { for name, team in github_team.this : name => team.slug }
}

output "team_ids" {
  description = "IDs of the managed teams, by name."
  value       = { for name, team in github_team.this : name => team.id }
}

# The variable rather than the resource, so that it is always known while planning.
output "restricts_actions" {
  description = "Whether the organization restricts which actions its repositories may run."
  value       = var.restrict_actions_to_verified
}

# GitHub refuses it for a repository while the organization doesn't allow it, so whatever
# uses this output waits for the organization's setting.
output "allows_actions_to_create_and_approve_prs" {
  description = "Whether repositories may let their workflows create and approve pull requests."
  value       = var.allow_actions_to_create_and_approve_prs

  depends_on = [github_actions_organization_workflow_permissions.this]
}
