# Plan-only tests of modules/repository with a mocked provider: nothing contacts
# GitHub or runs gh.

mock_provider "github" {}

# From defaults.repository.auto.tfvars.
variable "repository_defaults" {
  type = any
}

variables {
  name       = "my-repo"
  visibility = "private"
  existing = {
    description  = "Existing description"
    homepage_url = "https://example.com"
    topics       = ["existing"]
    visibility   = "private"
  }

  license_template                        = var.repository_defaults.license_template
  is_template                             = var.repository_defaults.is_template
  has_issues                              = var.repository_defaults.has_issues
  has_projects                            = var.repository_defaults.has_projects
  has_wiki                                = var.repository_defaults.has_wiki
  has_discussions                         = var.repository_defaults.has_discussions
  protect_default_branch                  = var.repository_defaults.protect_default_branch
  required_status_checks                  = var.repository_defaults.required_status_checks
  required_status_checks_integration_id   = var.repository_defaults.required_status_checks_integration_id
  enable_secret_scanning                  = var.repository_defaults.enable_secret_scanning
  enable_private_vulnerability_reporting  = var.repository_defaults.enable_private_vulnerability_reporting
  enable_codeql_default_setup             = var.repository_defaults.enable_codeql_default_setup
  codeql_languages                        = var.repository_defaults.codeql_languages
  codeql_query_suite                      = var.repository_defaults.codeql_query_suite
  allow_squash_merge                      = var.repository_defaults.allow_squash_merge
  allow_merge_commit                      = var.repository_defaults.allow_merge_commit
  allow_rebase_merge                      = var.repository_defaults.allow_rebase_merge
  squash_merge_commit_title               = var.repository_defaults.squash_merge_commit_title
  squash_merge_commit_message             = var.repository_defaults.squash_merge_commit_message
  delete_branch_on_merge                  = var.repository_defaults.delete_branch_on_merge
  allow_auto_merge                        = var.repository_defaults.allow_auto_merge
  allow_update_branch                     = var.repository_defaults.allow_update_branch
  web_commit_signoff_required             = var.repository_defaults.web_commit_signoff_required
  archive_on_destroy                      = var.repository_defaults.archive_on_destroy
  required_approving_review_count         = var.repository_defaults.required_approving_review_count
  dismiss_stale_reviews_on_push           = var.repository_defaults.dismiss_stale_reviews_on_push
  require_last_push_approval              = var.repository_defaults.require_last_push_approval
  required_review_thread_resolution       = var.repository_defaults.required_review_thread_resolution
  require_code_owner_review               = var.repository_defaults.require_code_owner_review
  strict_required_status_checks           = var.repository_defaults.strict_required_status_checks
  require_signed_commits                  = var.repository_defaults.require_signed_commits
  require_linear_history                  = var.repository_defaults.require_linear_history
  require_code_scanning_results           = var.repository_defaults.require_code_scanning_results
  code_scanning_alerts_threshold          = var.repository_defaults.code_scanning_alerts_threshold
  code_scanning_security_alerts_threshold = var.repository_defaults.code_scanning_security_alerts_threshold
  protect_release_tags                    = var.repository_defaults.protect_release_tags
  release_tag_patterns                    = var.repository_defaults.release_tag_patterns
  restrict_actions_to_verified            = var.repository_defaults.restrict_actions_to_verified
  allowed_actions_patterns                = var.repository_defaults.allowed_actions_patterns
  allow_actions_to_create_and_approve_prs = var.repository_defaults.allow_actions_to_create_and_approve_prs
  fork_pr_approval_policy                 = var.repository_defaults.fork_pr_approval_policy
  enable_immutable_releases               = var.repository_defaults.enable_immutable_releases
  require_actions_lockfile                = var.repository_defaults.require_actions_lockfile
}

run "create_missing_repository" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    existing   = null
    visibility = "public"
  }

  assert {
    condition     = github_repository.this.visibility == "public" && github_repository.this.auto_init
    error_message = "A missing repository must be created with the stated visibility."
  }

  assert {
    condition     = github_repository.this.license_template == "mit"
    error_message = "A new repository gets the MIT licence by default."
  }
}

run "create_without_license" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    existing         = null
    license_template = null
  }

  assert {
    condition     = github_repository.this.license_template == null
    error_message = "license_template = null must mean no licence."
  }
}

run "archive_on_destroy_by_default" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = github_repository.this.archive_on_destroy
    error_message = "By default, a repository must be archived instead of deleted."
  }
}

run "delete_on_destroy" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    archive_on_destroy = false
  }

  assert {
    condition     = !github_repository.this.archive_on_destroy
    error_message = "archive_on_destroy = false must reach the repository."
  }
}

run "visibility_must_be_filled_in" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = ""
  }

  expect_failures = [var.visibility]
}

run "visibility_must_be_set" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = null
  }

  expect_failures = [var.visibility]
}

# Nothing may be assumed about the repository's CI.
run "generic_defaults" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = github_repository.this.has_issues && !github_repository.this.has_wiki
    error_message = "The features must follow the hardened defaults."
  }

  assert {
    condition     = endswith(terraform_data.codeql_default_setup[0].triggers_replace[1], "query_suite=default -f languages[]=actions")
    error_message = "CodeQL must only analyse the workflows by default."
  }

  assert {
    condition     = one(one(one(github_repository_ruleset.protect_main[0].rules).required_code_scanning).required_code_scanning_tool).alerts_threshold == "errors" && one(one(one(github_repository_ruleset.protect_main[0].rules).required_code_scanning).required_code_scanning_tool).security_alerts_threshold == "high_or_higher"
    error_message = "By default, errors and high or critical security alerts must block a merge."
  }

  assert {
    condition     = length(one(github_repository_ruleset.protect_main[0].rules).required_status_checks) == 0
    error_message = "No status check may be required by default."
  }

  assert {
    condition     = one(github_actions_repository_permissions.this).allowed_actions == "selected" && length(one(one(github_actions_repository_permissions.this).allowed_actions_config).patterns_allowed) == 0
    error_message = "Actions must be restricted, without exceptions, by default."
  }

  assert {
    condition     = !github_workflow_repository_permissions.this.can_approve_pull_request_reviews
    error_message = "Workflows can't create or approve pull requests by default."
  }
}

run "allow_actions_to_create_prs" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    allow_actions_to_create_and_approve_prs = true
  }

  assert {
    condition     = github_workflow_repository_permissions.this.can_approve_pull_request_reviews && github_workflow_repository_permissions.this.default_workflow_permissions == "read"
    error_message = "Workflows must be able to create pull requests, with a token that stays read-only by default."
  }
}

run "codeql_strictness" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    codeql_query_suite                      = "extended"
    code_scanning_alerts_threshold          = "all"
    code_scanning_security_alerts_threshold = "medium_or_higher"
  }

  assert {
    condition     = endswith(terraform_data.codeql_default_setup[0].triggers_replace[1], "query_suite=extended -f languages[]=actions")
    error_message = "The query suite must reach CodeQL default setup."
  }

  assert {
    condition     = one(one(one(github_repository_ruleset.protect_main[0].rules).required_code_scanning).required_code_scanning_tool).alerts_threshold == "all" && one(one(one(github_repository_ruleset.protect_main[0].rules).required_code_scanning).required_code_scanning_tool).security_alerts_threshold == "medium_or_higher"
    error_message = "The thresholds must reach the ruleset."
  }
}

run "reject_unknown_codeql_strictness" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    codeql_query_suite                      = "security-extended"
    code_scanning_alerts_threshold          = "high_or_higher"
    code_scanning_security_alerts_threshold = "errors"
  }

  expect_failures = [var.codeql_query_suite, var.code_scanning_alerts_threshold, var.code_scanning_security_alerts_threshold]
}

run "required_status_checks" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    required_status_checks = ["test"]
  }

  assert {
    condition     = one(one(github_repository_ruleset.protect_main[0].rules).required_status_checks).strict_required_status_checks_policy
    error_message = "Required checks must run against the latest base branch."
  }

  assert {
    condition     = one(one(one(github_repository_ruleset.protect_main[0].rules).required_status_checks).required_check).context == "test" && one(one(one(github_repository_ruleset.protect_main[0].rules).required_status_checks).required_check).integration_id == 15368
    error_message = "The listed checks must be required, from GitHub Actions."
  }
}

run "squash_merge_only_by_default" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = github_repository.this.allow_squash_merge && !github_repository.this.allow_merge_commit && !github_repository.this.allow_rebase_merge && github_repository.this.delete_branch_on_merge
    error_message = "Only squash merging must be allowed, and merged branches deleted, by default."
  }

  assert {
    condition     = github_repository.this.squash_merge_commit_title == "PR_TITLE" && github_repository.this.squash_merge_commit_message == "PR_BODY"
    error_message = "A squash merge must use the title and body of the pull request by default."
  }

  assert {
    condition     = jsonencode(one(one(github_repository_ruleset.protect_main[0].rules).pull_request).allowed_merge_methods) == jsonencode(["squash"])
    error_message = "The ruleset must only allow squash merging by default."
  }
}

run "allow_rebase_merge" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    allow_rebase_merge = true
  }

  assert {
    condition     = github_repository.this.allow_rebase_merge && jsonencode(one(one(github_repository_ruleset.protect_main[0].rules).pull_request).allowed_merge_methods) == jsonencode(["squash", "rebase"])
    error_message = "The repository and its ruleset must allow the same merge methods."
  }
}

run "allow_merge_commit" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    allow_squash_merge     = false
    allow_merge_commit     = true
    require_linear_history = false
  }

  assert {
    condition     = github_repository.this.allow_merge_commit && !github_repository.this.allow_squash_merge && jsonencode(one(one(github_repository_ruleset.protect_main[0].rules).pull_request).allowed_merge_methods) == jsonencode(["merge"])
    error_message = "The repository and its ruleset must allow the same merge methods."
  }
}

run "reject_no_merge_method" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    allow_squash_merge = false
  }

  expect_failures = [var.allow_squash_merge]
}

run "reject_merge_commit_with_linear_history" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    allow_merge_commit = true
  }

  expect_failures = [var.allow_merge_commit]
}

run "reject_unknown_squash_commit_format" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    squash_merge_commit_title   = "PR_BODY"
    squash_merge_commit_message = "PR_TITLE"
  }

  expect_failures = [var.squash_merge_commit_title, var.squash_merge_commit_message]
}

run "adopt_keeps_unset_descriptive_settings" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = github_repository.this.visibility == "private"
    error_message = "Adoption must not change the stated visibility."
  }

  assert {
    condition     = github_repository.this.description == "Existing description" && github_repository.this.homepage_url == "https://example.com"
    error_message = "Unset description and homepage_url must keep the current ones."
  }

  assert {
    condition     = tolist(github_repository.this.topics) == tolist(["existing"])
    error_message = "Unset topics must keep the current ones."
  }
}

run "adopt_clears_empty_descriptive_settings" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    description  = ""
    homepage_url = ""
    topics       = []
  }

  assert {
    condition     = github_repository.this.description == "" && github_repository.this.homepage_url == ""
    error_message = "An empty string must clear description and homepage_url."
  }

  assert {
    condition     = length(github_repository.this.topics) == 0
    error_message = "An empty list must clear the topics."
  }
}

run "warn_when_made_public" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = "public"
  }

  expect_failures = [check.not_made_public]
}

run "organization_restricts_actions" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    organization_restricts_actions = true
  }

  assert {
    condition     = length(github_actions_repository_permissions.this) == 0 && github_workflow_repository_permissions.this.default_workflow_permissions == "read"
    error_message = "Only the allowed actions must be left to the organization."
  }
}

run "unavailable_features_are_left_alone" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    protect_default_branch                 = false
    protect_release_tags                   = false
    enable_secret_scanning                 = false
    enable_codeql_default_setup            = false
    enable_private_vulnerability_reporting = false
  }

  assert {
    condition     = length(github_repository_ruleset.protect_main) == 0 && length(github_repository_ruleset.release_tags) == 0 && output.default_branch_ruleset_id == null
    error_message = "Rulesets must be optional, because GitHub Free refuses them for private repositories."
  }

  assert {
    condition     = length(terraform_data.codeql_default_setup) == 0 && length(terraform_data.private_vulnerability_reporting) == 0
    error_message = "A private repository must not turn off what GitHub may not offer."
  }
}

run "public_repository_turns_features_off" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    existing                               = null
    visibility                             = "public"
    enable_secret_scanning                 = false
    enable_codeql_default_setup            = false
    require_code_scanning_results          = false
    enable_private_vulnerability_reporting = false
  }

  assert {
    condition     = one(one(github_repository.this.security_and_analysis).secret_scanning).status == "disabled" && terraform_data.codeql_default_setup[0].triggers_replace[1] == "-f state=not-configured" && length(terraform_data.private_vulnerability_reporting) == 1
    error_message = "A public repository must turn off what is set to false."
  }
}
