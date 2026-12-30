locals {
  login      = var.existing.login
  plan       = try(var.existing.plan.name, null)
  enterprise = local.plan == "enterprise"
}

# On destroy the provider sets the billing email to email@example.com, hence
# prevent_destroy. It also stops a plan that would remove the members and teams
# because var.organization of the root module was removed.
resource "github_organization_settings" "this" {
  # Descriptive settings: unset keeps whatever GitHub has.
  billing_email    = var.billing_email != null ? var.billing_email : var.existing.billing_email
  name             = var.name != null ? var.name : var.existing.name
  description      = var.description != null ? var.description : var.existing.description
  company          = var.company != null ? var.company : var.existing.company
  blog             = var.blog != null ? var.blog : var.existing.blog
  email            = var.email != null ? var.email : var.existing.email
  location         = var.location != null ? var.location : var.existing.location
  twitter_username = var.twitter_username != null ? var.twitter_username : var.existing.twitter_username

  default_repository_permission = var.default_repository_permission

  members_can_create_repositories = anytrue([
    var.members_can_create_public_repositories,
    var.members_can_create_private_repositories,
    var.members_can_create_internal_repositories,
  ])
  members_can_create_public_repositories  = var.members_can_create_public_repositories
  members_can_create_private_repositories = var.members_can_create_private_repositories
  # Only organizations on GitHub Enterprise have this setting.
  members_can_create_internal_repositories = local.enterprise ? var.members_can_create_internal_repositories : null

  members_can_create_pages         = var.members_can_create_public_pages || var.members_can_create_private_pages
  members_can_create_public_pages  = var.members_can_create_public_pages
  members_can_create_private_pages = var.members_can_create_private_pages

  members_can_fork_private_repositories = var.members_can_fork_private_repositories

  has_organization_projects   = var.has_organization_projects
  has_repository_projects     = var.has_repository_projects
  web_commit_signoff_required = var.web_commit_signoff_required

  lifecycle {
    prevent_destroy = true

    # Deprecated by GitHub in favour of security configurations, see security.tf.
    ignore_changes = [
      advanced_security_enabled_for_new_repositories,
      dependabot_alerts_enabled_for_new_repositories,
      dependabot_security_updates_enabled_for_new_repositories,
      dependency_graph_enabled_for_new_repositories,
      secret_scanning_enabled_for_new_repositories,
      secret_scanning_push_protection_enabled_for_new_repositories,
    ]

    precondition {
      condition     = local.enterprise || !var.members_can_create_internal_repositories
      error_message = "${local.login}: members_can_create_internal_repositories needs GitHub Enterprise."
    }

    precondition {
      condition     = local.enterprise || var.members_can_create_public_repositories || !var.members_can_create_private_repositories
      error_message = "${local.login}: letting members create private but not public repositories needs GitHub Enterprise Cloud."
    }
  }
}

# A warning, not an error: GitHub has no API to change it.
check "two_factor_required" {
  assert {
    condition     = !var.warn.two_factor_required || var.existing.two_factor_requirement_enabled == true
    error_message = "${local.login} doesn't require two-factor authentication. Turn it on under Settings > Authentication security. Members without it lose access until they enable it. If this is deliberate, set warn.two_factor_required to false."
  }
}

# Warnings for the same reason.
check "repositories_protected_from_their_admins" {
  assert {
    condition     = !var.warn.members_can_delete_repositories || var.existing.members_can_delete_repositories != true
    error_message = "Members of ${local.login} with admin access to a repository can delete or transfer it. Turn that off under Settings > Member privileges. If this is deliberate, set warn.members_can_delete_repositories to false."
  }

  assert {
    condition     = !var.warn.members_can_change_repo_visibility || var.existing.members_can_change_repo_visibility != true
    error_message = "Members of ${local.login} with admin access to a repository can make it public. Turn that off under Settings > Member privileges. If this is deliberate, set warn.members_can_change_repo_visibility to false."
  }
}

# Not supported by the provider; see the note in security.tf on how gh-applied
# settings behave.
resource "terraform_data" "deploy_keys" {
  triggers_replace = [
    var.existing.id,
    var.deploy_keys_enabled,
  ]

  provisioner "local-exec" {
    command = "gh api --method PATCH orgs/${local.login} -F deploy_keys_enabled_for_repositories=${var.deploy_keys_enabled} --silent"
  }
}

check "deploy_keys_in_use" {
  assert {
    condition     = var.deploy_keys_enabled || var.existing.deploy_keys_enabled_for_repositories != true
    error_message = "${local.login} allows deploy keys, but deploy_keys_enabled is false. Turning them off disables every existing deploy key. If something still uses one, set deploy_keys_enabled to true. If this plan doesn't turn them off, they were turned on again on GitHub: see Known gaps in docs/organizations.md."
  }
}
