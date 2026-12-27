locals {
  has_reviewers = length(var.reviewer_user_ids) + length(var.reviewer_team_ids) > 0

  # The keys keep ~DEFAULT_BRANCH, because the name of a new repository's default
  # branch isn't known while planning.
  deployment_policies = merge(
    {
      for pattern in var.deployment_branch_patterns :
      "branch:${pattern}" => { type = "branch", name = pattern == "~DEFAULT_BRANCH" ? var.default_branch : pattern }
      if var.restrict_deployment_refs
    },
    {
      for pattern in var.deployment_tag_patterns : "tag:${pattern}" => { type = "tag", name = pattern }
      if var.restrict_deployment_refs
    },
  )

  unlisted_policies = [
    for policy in var.existing_deployment_policies : policy
    if var.restrict_deployment_refs && !contains([for listed in values(local.deployment_policies) : "${listed.type}:${listed.name}"], policy)
  ]
}

# Destroying an environment deletes it on GitHub, with its secrets.
resource "github_repository_environment" "this" {
  repository  = var.repository
  environment = var.name

  can_admins_bypass = var.can_admins_bypass
  wait_timer        = var.wait_timer
  # GitHub only has this as part of the reviewers.
  prevent_self_review = var.prevent_self_review && local.has_reviewers

  dynamic "reviewers" {
    for_each = local.has_reviewers ? [1] : []
    content {
      users = var.reviewer_user_ids
      teams = var.reviewer_team_ids
    }
  }

  # Never protected_branches: that ignores rulesets, and lets every branch deploy if the
  # repository has no classic branch protection.
  dynamic "deployment_branch_policy" {
    for_each = var.restrict_deployment_refs ? [1] : []
    content {
      protected_branches     = false
      custom_branch_policies = true
    }
  }

  lifecycle {
    precondition {
      condition     = !contains(keys(local.deployment_policies), "branch:~DEFAULT_BRANCH") || !contains(keys(local.deployment_policies), "branch:${var.default_branch}")
      error_message = "${var.name}: deployment_branch_patterns lists the default branch twice, as ~DEFAULT_BRANCH and by its name. Remove one of them."
    }
  }
}

resource "github_repository_environment_deployment_policy" "this" {
  for_each = local.deployment_policies

  repository     = var.repository
  environment    = github_repository_environment.this.environment
  branch_pattern = each.value.type == "branch" ? each.value.name : null
  tag_pattern    = each.value.type == "tag" ? each.value.name : null
}

resource "github_actions_environment_variable" "this" {
  for_each = var.variables

  repository    = var.repository
  environment   = github_repository_environment.this.environment
  variable_name = each.key
  value         = each.value
}

check "all_deployment_patterns_listed" {
  assert {
    condition     = length(local.unlisted_policies) == 0
    error_message = "${var.name}: GitHub also lets these deploy, although they aren't listed: ${join(", ", local.unlisted_policies)}. Unless this plan removes them, list them or delete them on GitHub."
  }
}
