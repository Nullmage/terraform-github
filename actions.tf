resource "github_actions_repository_permissions" "this" {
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

# Least-privilege GITHUB_TOKEN; Actions may not approve pull requests.
resource "github_workflow_repository_permissions" "this" {
  repository                       = github_repository.this.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}
