# Look every repository up: if it exists it is adopted (imported), otherwise
# created. A missing repository yields null attributes, not an error.
data "github_repository" "existing" {
  for_each = local.repositories

  full_name = "${var.owner}/${each.key}"

  lifecycle {
    # Misspelled settings would otherwise be ignored.
    precondition {
      condition     = length(local.unknown_repository_settings[each.key]) == 0
      error_message = "Unknown settings for ${each.key}, in repositories, repository_overrides or the defaults: ${join(", ", local.unknown_repository_settings[each.key])}."
    }

    precondition {
      condition     = length(local.unavailable_repository_settings[each.key]) == 0
      error_message = "${each.key}: GitHub Free doesn't offer these settings for private repositories: ${join(", ", local.unavailable_repository_settings[each.key])}. Remove them from the repository and from repository_overrides. If ${var.owner} has a paid plan, set subscription."
    }

    precondition {
      condition     = length(local.unavailable_environment_settings[each.key]) == 0
      error_message = "${each.key}: for private and internal repositories, GitHub only offers these settings on Enterprise: ${join(", ", local.unavailable_environment_settings[each.key])}. Remove them from the repository and from repository_overrides."
    }

    precondition {
      condition     = local.repositories[each.key].existing_ruleset_id == null || local.repositories[each.key].protect_default_branch
      error_message = "${each.key}: existing_ruleset_id needs protect_default_branch, which is off. Remove existing_ruleset_id, or turn protect_default_branch on."
    }

    # GitHub refuses these in an organization that restricts actions.
    precondition {
      condition     = !local.organization_restricts_actions || length(setintersection(keys(local.stated_repository_settings[each.key]), ["restrict_actions_to_verified", "allowed_actions_patterns"])) == 0
      error_message = "${each.key}: ${var.owner} restricts actions for all its repositories. Remove restrict_actions_to_verified and allowed_actions_patterns from the repository and from repository_overrides, and set them in organization instead."
    }

    # GitHub refuses this too.
    precondition {
      condition     = !local.manage_organization || local.organization_settings.allow_actions_to_create_and_approve_prs || !local.repositories[each.key].allow_actions_to_create_and_approve_prs
      error_message = "${each.key}: ${var.owner} doesn't let workflows create and approve pull requests. Set allow_actions_to_create_and_approve_prs = true in organization too, or remove it from the repository and from repository_overrides."
    }
  }
}

# Import blocks belong in the root module, so these can't live in
# modules/repository. They are no-ops for anything already in state.
import {
  for_each = toset([for name, repository in data.github_repository.existing : name if repository.repo_id != null])
  to       = module.repositories[each.key].github_repository.this
  id       = each.key
}

# Adopt an existing branch ruleset instead of creating a duplicate.
import {
  for_each = { for name, settings in local.repositories : name => settings.existing_ruleset_id if settings.existing_ruleset_id != null && settings.protect_default_branch }
  to       = module.repositories[each.key].github_repository_ruleset.protect_main[0]
  id       = "${each.key}:${each.value}"
}

locals {
  # Only known once the repository exists, so whatever uses it waits for that.
  repository_names = { for name, repository in module.repositories : name => basename(repository.full_name) }
}

module "repositories" {
  source   = "./modules/repository"
  for_each = local.repositories

  name = each.key
  # The variable's type picks the attributes the module needs.
  existing = data.github_repository.existing[each.key].repo_id == null ? null : data.github_repository.existing[each.key]

  template_repository                     = each.value.template_repository
  license_template                        = each.value.license_template
  description                             = each.value.description
  homepage_url                            = each.value.homepage_url
  topics                                  = each.value.topics
  visibility                              = each.value.visibility
  is_template                             = each.value.is_template
  has_issues                              = each.value.has_issues
  has_projects                            = each.value.has_projects
  has_wiki                                = each.value.has_wiki
  has_discussions                         = each.value.has_discussions
  protect_default_branch                  = each.value.protect_default_branch
  required_status_checks                  = each.value.required_status_checks
  required_status_checks_integration_id   = each.value.required_status_checks_integration_id
  enable_secret_scanning                  = each.value.enable_secret_scanning
  enable_private_vulnerability_reporting  = each.value.enable_private_vulnerability_reporting
  enable_codeql_default_setup             = each.value.enable_codeql_default_setup
  codeql_languages                        = each.value.codeql_languages
  codeql_query_suite                      = each.value.codeql_query_suite
  allow_squash_merge                      = each.value.allow_squash_merge
  allow_merge_commit                      = each.value.allow_merge_commit
  allow_rebase_merge                      = each.value.allow_rebase_merge
  squash_merge_commit_title               = each.value.squash_merge_commit_title
  squash_merge_commit_message             = each.value.squash_merge_commit_message
  delete_branch_on_merge                  = each.value.delete_branch_on_merge
  allow_auto_merge                        = each.value.allow_auto_merge
  allow_update_branch                     = each.value.allow_update_branch
  web_commit_signoff_required             = each.value.web_commit_signoff_required
  archive_on_destroy                      = each.value.archive_on_destroy
  required_approving_review_count         = each.value.required_approving_review_count
  dismiss_stale_reviews_on_push           = each.value.dismiss_stale_reviews_on_push
  require_last_push_approval              = each.value.require_last_push_approval
  required_review_thread_resolution       = each.value.required_review_thread_resolution
  require_code_owner_review               = each.value.require_code_owner_review
  strict_required_status_checks           = each.value.strict_required_status_checks
  require_signed_commits                  = each.value.require_signed_commits
  require_linear_history                  = each.value.require_linear_history
  require_code_scanning_results           = each.value.require_code_scanning_results
  code_scanning_alerts_threshold          = each.value.code_scanning_alerts_threshold
  code_scanning_security_alerts_threshold = each.value.code_scanning_security_alerts_threshold
  protect_release_tags                    = each.value.protect_release_tags
  release_tag_patterns                    = each.value.release_tag_patterns
  secret_scanning_non_provider_patterns   = each.value.secret_scanning_non_provider_patterns
  restrict_actions_to_verified            = each.value.restrict_actions_to_verified
  allowed_actions_patterns                = each.value.allowed_actions_patterns
  fork_pr_approval_policy                 = each.value.fork_pr_approval_policy
  enable_immutable_releases               = each.value.enable_immutable_releases
  require_actions_lockfile                = each.value.require_actions_lockfile

  organization_restricts_actions = local.organization_restricts_actions

  # The precondition above rejects a difference. This only applies the organization's
  # setting first.
  allow_actions_to_create_and_approve_prs = each.value.allow_actions_to_create_and_approve_prs && (local.manage_organization ? module.organization[0].allows_actions_to_create_and_approve_prs : true)
}
