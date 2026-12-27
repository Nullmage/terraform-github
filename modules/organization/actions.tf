resource "github_actions_organization_permissions" "this" {
  enabled_repositories = "all"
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
resource "github_actions_organization_workflow_permissions" "this" {
  organization_slug                = local.login
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = var.allow_actions_to_create_and_approve_prs
}

# Not supported by the provider; see the note in security.tf on how gh-applied
# settings behave.
resource "terraform_data" "fork_pr_approval" {
  triggers_replace = [
    var.existing.id,
    var.fork_pr_approval_policy,
  ]

  provisioner "local-exec" {
    command = "gh api --method PUT orgs/${local.login}/actions/permissions/fork-pr-contributor-approval -f approval_policy=${var.fork_pr_approval_policy} --silent"
  }

  depends_on = [github_actions_organization_permissions.this]
}
