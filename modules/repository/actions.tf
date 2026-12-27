# When the organization restricts actions, its policy applies to every repository and
# GitHub refuses a list of allowed actions per repository (409 Conflict).
resource "github_actions_repository_permissions" "this" {
  count = var.organization_restricts_actions ? 0 : 1

  repository           = github_repository.this.name
  enabled              = true
  allowed_actions      = var.restrict_actions_to_verified ? "selected" : "all"
  sha_pinning_required = true

  dynamic "allowed_actions_config" {
    for_each = var.restrict_actions_to_verified ? [1] : []
    content {
      github_owned_allowed = true
      verified_allowed     = true
      patterns_allowed     = var.allowed_actions_patterns
    }
  }
}

# Least-privilege GITHUB_TOKEN. Despite its name, can_approve_pull_request_reviews also
# decides whether Actions may create pull requests.
resource "github_workflow_repository_permissions" "this" {
  repository                       = github_repository.this.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = var.allow_actions_to_create_and_approve_prs
}

# The settings below are not supported by the provider; see the note in
# security.tf on how gh-applied settings behave.

# Applies to public repositories only.
resource "terraform_data" "fork_pr_approval" {
  count = local.public ? 1 : 0

  triggers_replace = [
    github_repository.this.repo_id,
    var.fork_pr_approval_policy,
  ]

  provisioner "local-exec" {
    command = "gh api --method PUT ${local.repo_api}/actions/permissions/fork-pr-contributor-approval -f approval_policy=${var.fork_pr_approval_policy} --silent"
  }

  depends_on = [github_actions_repository_permissions.this]
}

# Create-only: destroying this resource leaves the policy in place on GitHub, and
# -replace creates a second one.
resource "terraform_data" "actions_lockfile_policy" {
  count = var.require_actions_lockfile ? 1 : 0

  triggers_replace = [github_repository.this.repo_id]

  provisioner "local-exec" {
    command = "gh api --method POST ${local.repo_api}/actions/policies -f name=require-lockfile -f enforcement=active -f rules[][type]=require_lockfile --silent"
  }

  depends_on = [github_actions_repository_permissions.this]
}
