# Plan-only tests of modules/environment with a mocked provider: nothing contacts
# GitHub.

mock_provider "github" {}

# From defaults.environment.auto.tfvars.
variable "environment_defaults" {
  type = any
}

variables {
  repository     = "my-repo"
  default_branch = "trunk"
  name           = "production"

  restrict_deployment_refs   = var.environment_defaults.restrict_deployment_refs
  deployment_branch_patterns = var.environment_defaults.deployment_branch_patterns
  deployment_tag_patterns    = var.environment_defaults.deployment_tag_patterns
  reviewer_user_ids          = []
  reviewer_team_ids          = []
  prevent_self_review        = var.environment_defaults.prevent_self_review
  can_admins_bypass          = var.environment_defaults.can_admins_bypass
  wait_timer                 = var.environment_defaults.wait_timer
  variables                  = var.environment_defaults.variables
}

run "secure_defaults" {
  command = plan

  module {
    source = "./modules/environment"
  }

  assert {
    condition     = !github_repository_environment.this.can_admins_bypass && length(github_repository_environment.this.reviewers) == 0
    error_message = "Admins can't bypass the rules by default, and there are no reviewers."
  }

  assert {
    condition     = github_repository_environment.this.deployment_branch_policy[0].custom_branch_policies && !github_repository_environment.this.deployment_branch_policy[0].protected_branches
    error_message = "Deployments must be restricted by pattern, because protected_branches ignores rulesets."
  }

  assert {
    condition     = { for key, policy in github_repository_environment_deployment_policy.this : key => policy.branch_pattern } == { "branch:~DEFAULT_BRANCH" = "trunk" }
    error_message = "Only the default branch may deploy by default."
  }
}

run "all_settings" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    deployment_branch_patterns = ["release/*"]
    deployment_tag_patterns    = ["v*"]
    reviewer_user_ids          = [1, 2]
    reviewer_team_ids          = [3]
    prevent_self_review        = true
    wait_timer                 = 30
    variables                  = { REGION = "eu-north-1" }
  }

  assert {
    condition     = github_repository_environment.this.reviewers[0].users == toset([1, 2]) && github_repository_environment.this.reviewers[0].teams == toset([3])
    error_message = "Users and teams must both become reviewers."
  }

  assert {
    condition     = github_repository_environment.this.prevent_self_review && github_repository_environment.this.wait_timer == 30
    error_message = "The protection rules must be set."
  }

  assert {
    condition     = github_repository_environment_deployment_policy.this["branch:release/*"].branch_pattern == "release/*" && github_repository_environment_deployment_policy.this["tag:v*"].tag_pattern == "v*"
    error_message = "Every pattern must become a policy of its own type."
  }

  assert {
    condition     = github_actions_environment_variable.this["REGION"].value == "eu-north-1"
    error_message = "The variables must be set."
  }
}

run "self_review_needs_reviewers" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    prevent_self_review = true
  }

  assert {
    condition     = !github_repository_environment.this.prevent_self_review
    error_message = "Without reviewers, GitHub has no setting for self-review."
  }
}

run "unrestricted" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    restrict_deployment_refs     = false
    existing_deployment_policies = ["branch:old"]
  }

  assert {
    condition     = length(github_repository_environment.this.deployment_branch_policy) == 0 && length(github_repository_environment_deployment_policy.this) == 0
    error_message = "Without the restriction, there must be no policies."
  }
}

run "listed_patterns_give_no_warning" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    deployment_tag_patterns      = ["v*"]
    existing_deployment_policies = ["branch:trunk", "tag:v*"]
  }
}

run "warn_about_unlisted_patterns" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    existing_deployment_policies = ["branch:trunk", "branch:*"]
  }

  expect_failures = [check.all_deployment_patterns_listed]
}

run "reject_no_patterns" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    deployment_branch_patterns = []
  }

  expect_failures = [var.deployment_branch_patterns]
}

run "reject_ruleset_style_tag_pattern" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    deployment_tag_patterns = ["refs/tags/v*"]
  }

  expect_failures = [var.deployment_tag_patterns]
}

run "reject_default_branch_listed_twice" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    deployment_branch_patterns = ["~DEFAULT_BRANCH", "trunk"]
  }

  expect_failures = [github_repository_environment.this]
}

run "reject_too_many_reviewers" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    reviewer_user_ids = [1, 2, 3, 4]
    reviewer_team_ids = [5, 6, 7]
  }

  expect_failures = [var.reviewer_user_ids]
}

run "reject_too_long_wait" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    wait_timer = 43201
  }

  expect_failures = [var.wait_timer]
}

run "reject_empty_name" {
  command = plan

  module {
    source = "./modules/environment"
  }

  variables {
    name = ""
  }

  expect_failures = [var.name]
}
