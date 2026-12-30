# Plan-only tests of modules/organization with a mocked provider: nothing contacts
# GitHub or runs gh.

mock_provider "github" {
  mock_data "github_rest_api" {
    defaults = { body = "[]" }
  }
}

# From defaults.organization.auto.tfvars.
variable "organization_defaults" {
  type = any
}

variable "free_organization_defaults" {
  type = any
}

variables {
  default_repository_permission = "none"
  existing = {
    id                             = 1
    login                          = "my-org"
    billing_email                  = "billing@example.com"
    description                    = "Existing description"
    two_factor_requirement_enabled = true
    plan                           = { name = "free" }
  }
  existing_members = { alice = "admin", bob = "admin", carol = "member" }

  members_can_create_public_repositories   = var.organization_defaults.members_can_create_public_repositories
  members_can_create_private_repositories  = var.organization_defaults.members_can_create_private_repositories
  members_can_create_internal_repositories = var.organization_defaults.members_can_create_internal_repositories
  members_can_create_public_pages          = var.organization_defaults.members_can_create_public_pages
  members_can_create_private_pages         = var.organization_defaults.members_can_create_private_pages
  members_can_fork_private_repositories    = var.organization_defaults.members_can_fork_private_repositories
  deploy_keys_enabled                      = var.organization_defaults.deploy_keys_enabled
  has_organization_projects                = var.organization_defaults.has_organization_projects
  has_repository_projects                  = var.organization_defaults.has_repository_projects
  web_commit_signoff_required              = var.organization_defaults.web_commit_signoff_required
  restrict_actions_to_verified             = var.organization_defaults.restrict_actions_to_verified
  allowed_actions_patterns                 = var.organization_defaults.allowed_actions_patterns
  allow_actions_to_create_and_approve_prs  = var.organization_defaults.allow_actions_to_create_and_approve_prs
  fork_pr_approval_policy                  = var.organization_defaults.fork_pr_approval_policy
  enable_private_secret_scanning           = var.organization_defaults.enable_private_secret_scanning
  protect_default_branches                 = var.free_organization_defaults.protect_default_branches
  protect_release_tags                     = var.free_organization_defaults.protect_release_tags
  release_tag_patterns                     = var.organization_defaults.release_tag_patterns
  protect_default_branches_except          = var.organization_defaults.protect_default_branches_except
  required_approving_review_count          = var.organization_defaults.required_approving_review_count
  dismiss_stale_reviews_on_push            = var.organization_defaults.dismiss_stale_reviews_on_push
  required_review_thread_resolution        = var.organization_defaults.required_review_thread_resolution
  warn                                     = var.organization_defaults.warn
}

run "secure_defaults" {
  command = plan

  module {
    source = "./modules/organization"
  }

  assert {
    condition     = !github_organization_settings.this.members_can_create_repositories && !github_organization_settings.this.members_can_create_pages && !github_organization_settings.this.members_can_fork_private_repositories
    error_message = "Members can't create repositories or Pages, or fork private repositories, by default."
  }

  assert {
    condition     = github_actions_organization_permissions.this.allowed_actions == "selected" && github_actions_organization_permissions.this.sha_pinning_required && !github_actions_organization_workflow_permissions.this.can_approve_pull_request_reviews
    error_message = "Actions must be restricted by default."
  }

  assert {
    condition     = length(github_organization_ruleset.default_branches) == 0 && length(github_membership.this) == 0 && length(github_team.this) == 0
    error_message = "On GitHub Free there are no rulesets. Members and teams are opt-in."
  }

  assert {
    condition     = terraform_data.deploy_keys.triggers_replace[1] == false
    error_message = "Deploy keys are off by default."
  }

  assert {
    condition     = strcontains(local.security_configuration_args["public"], "secret_scanning=enabled") && strcontains(local.security_configuration_args["private"], "secret_scanning=disabled")
    error_message = "Secret scanning is only on by default where it is free."
  }
}

run "allow_actions_to_create_prs" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    allow_actions_to_create_and_approve_prs = true
  }

  assert {
    condition     = github_actions_organization_workflow_permissions.this.can_approve_pull_request_reviews && github_actions_organization_workflow_permissions.this.default_workflow_permissions == "read"
    error_message = "Workflows must be able to create pull requests, with a token that stays read-only by default."
  }
}

run "keep_unset_profile_fields" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    company = "New company"
  }

  assert {
    condition     = github_organization_settings.this.billing_email == "billing@example.com" && github_organization_settings.this.description == "Existing description" && github_organization_settings.this.company == "New company"
    error_message = "Unset profile fields must keep the current values."
  }
}

run "creation_rights" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members_can_create_public_repositories = true
  }

  assert {
    condition     = github_organization_settings.this.members_can_create_repositories && !github_organization_settings.this.members_can_create_private_repositories
    error_message = "The overall switch must follow from the rights per type."
  }
}

run "reject_missing_repository_permission" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    default_repository_permission = null
  }

  expect_failures = [var.default_repository_permission]
}

run "reject_empty_profile_field" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    description = ""
  }

  expect_failures = [var.description]
}

run "reject_private_only_creation" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members_can_create_private_repositories = true
  }

  expect_failures = [github_organization_settings.this]
}

run "reject_rulesets_on_free" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    protect_default_branches = true
    protect_release_tags     = true
  }

  expect_failures = [github_organization_ruleset.default_branches, github_organization_ruleset.release_tags]
}

run "rulesets_on_team" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing                 = merge(var.existing, { plan = { name = "team" } })
    protect_default_branches = var.organization_defaults.protect_default_branches
    protect_release_tags     = var.organization_defaults.protect_release_tags
  }

  assert {
    condition     = length(github_organization_ruleset.default_branches) == 1 && length(github_organization_ruleset.release_tags) == 1
    error_message = "Paid plans get the rulesets by default."
  }

  assert {
    condition = (
      length(github_organization_ruleset.default_branches[0].conditions[0].repository_name[0].exclude) == 0 &&
      github_organization_ruleset.default_branches[0].rules[0].pull_request[0].required_approving_review_count == 0 &&
      github_organization_ruleset.default_branches[0].rules[0].pull_request[0].dismiss_stale_reviews_on_push &&
      github_organization_ruleset.default_branches[0].rules[0].pull_request[0].required_review_thread_resolution
    )
    error_message = "By default, the ruleset covers every repository, dismisses stale approvals and requires resolved conversations, but no approvals."
  }
}

run "default_branch_ruleset_settings" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing                          = merge(var.existing, { plan = { name = "team" } })
    protect_default_branches          = true
    protect_release_tags              = true
    protect_default_branches_except   = ["legacy-*"]
    required_approving_review_count   = 2
    dismiss_stale_reviews_on_push     = false
    required_review_thread_resolution = false
  }

  assert {
    condition = (
      github_organization_ruleset.default_branches[0].rules[0].pull_request[0].required_approving_review_count == 2 &&
      !github_organization_ruleset.default_branches[0].rules[0].pull_request[0].dismiss_stale_reviews_on_push &&
      !github_organization_ruleset.default_branches[0].rules[0].pull_request[0].required_review_thread_resolution
    )
    error_message = "The pull request settings must reach the ruleset."
  }

  assert {
    condition     = join(",", github_organization_ruleset.default_branches[0].conditions[0].repository_name[0].exclude) == "legacy-*"
    error_message = "The ruleset must leave out the listed repositories."
  }

  assert {
    condition     = length(github_organization_ruleset.release_tags[0].conditions[0].repository_name[0].exclude) == 0
    error_message = "Release tags stay protected in every repository."
  }
}

run "reject_too_many_approvals" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    required_approving_review_count = 11
  }

  expect_failures = [var.required_approving_review_count]
}

run "warn_before_disabling_deploy_keys" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = merge(var.existing, { deploy_keys_enabled_for_repositories = true })
  }

  expect_failures = [check.deploy_keys_in_use]
}

run "reject_members_without_admin" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members = { alice = "member" }
  }

  expect_failures = [var.members]
}

run "reject_empty_members" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members = {}
  }

  expect_failures = [var.members]
}

run "reject_unknown_role" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members = { alice = "admin", bob = "owner" }
  }

  expect_failures = [var.members]
}

run "warn_about_unlisted_members" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members = { alice = "admin", bob = "admin" }
  }

  expect_failures = [check.all_members_listed]
}

run "warn_about_demotion_to_one_owner" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    members = { alice = "admin", bob = "member", carol = "member" }
  }

  expect_failures = [check.more_than_one_owner]
}

run "warn_without_two_factor" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = {
      id                             = 1
      login                          = "my-org"
      billing_email                  = "billing@example.com"
      two_factor_requirement_enabled = false
    }
  }

  expect_failures = [check.two_factor_required]
}

run "warn_when_admins_can_delete_or_publish" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = merge(var.existing, {
      members_can_delete_repositories    = true
      members_can_change_repo_visibility = true
    })
  }

  expect_failures = [check.repositories_protected_from_their_admins]
}

# A warning that isn't expected fails the test.
run "hide_accepted_warnings" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = merge(var.existing, {
      two_factor_requirement_enabled     = false
      members_can_delete_repositories    = true
      members_can_change_repo_visibility = true
    })
    existing_members = { alice = "admin" }
    warn = {
      two_factor_required                = false
      members_can_delete_repositories    = false
      members_can_change_repo_visibility = false
      single_owner                       = false
    }
  }
}

# These two share a check, so hiding one must not hide the other.
run "still_warn_about_visibility" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = merge(var.existing, { members_can_change_repo_visibility = true })
    warn     = merge(var.organization_defaults.warn, { members_can_delete_repositories = false })
  }

  expect_failures = [check.repositories_protected_from_their_admins]
}

run "still_warn_about_deletion" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing = merge(var.existing, { members_can_delete_repositories = true })
    warn     = merge(var.organization_defaults.warn, { members_can_change_repo_visibility = false })
  }

  expect_failures = [check.repositories_protected_from_their_admins]
}

run "reject_unset_warning" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    warn = merge(var.organization_defaults.warn, { single_owner = null })
  }

  expect_failures = [var.warn]
}

run "teams" {
  command = plan

  module {
    source = "./modules/organization"
  }

  variables {
    existing_teams   = { platform = { description = "Existing team", privacy = "secret" } }
    repository_names = { my-repo = "my-repo" }
    teams = {
      platform = {
        members      = ["alice", "carol"]
        repositories = { my-repo = "push", unmanaged = "pull" }
      }
      empty = {}
    }
  }

  assert {
    condition     = github_team.this["platform"].description == "Existing team" && github_team.this["platform"].privacy == "secret" && github_team.this["empty"].privacy == "closed"
    error_message = "An existing team keeps its unset settings."
  }

  assert {
    condition     = { for member in github_team_members.this["platform"].members : member.username => member.role } == { alice = "maintainer", carol = "member" }
    error_message = "Organization owners are always maintainers."
  }

  assert {
    condition     = toset(keys(github_team_members.this)) == toset(["platform"])
    error_message = "Without anyone listed, team membership is not managed."
  }

  assert {
    condition     = github_team_repository.this["platform/my-repo"].permission == "push" && github_team_repository.this["platform/unmanaged"].repository == "unmanaged"
    error_message = "Teams can get access to managed and other repositories."
  }
}
