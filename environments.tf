# The deployment environments of all repositories. config.tf fills in their defaults.
# They aren't part of modules/repository, because their reviewers can be teams, and
# modules/organization needs the repositories first.
locals {
  # A repository name can't contain a slash, so the keys are unique.
  environments = merge([
    for repository, settings in local.repositories : {
      for name, environment in settings.environments : "${repository}/${name}" => merge(environment, {
        repository = repository
        name       = name
        # urlencode() is for query strings, where a space is a plus.
        endpoint = "repos/${var.owner}/${repository}/environments/${replace(urlencode(name), "+", "%20")}"
        # How the provider starts the ID of everything in the environment. It uses colons
        # to separate the parts.
        import_id = "${repository}:${replace(name, ":", "??")}"
        # GitHub ignores the case of these, and stores variables in upper case.
        reviewer_users = distinct([for login in environment.reviewer_users : lower(login)])
        reviewer_teams = distinct(environment.reviewer_teams)
        variables      = { for variable, value in environment.variables : upper(variable) => value }
      })
    }
  ]...)

  environment_variables = merge([
    for key, environment in local.environments : {
      for variable in keys(environment.variables) : "${key}/${variable}" => { environment = key, variable = variable }
    }
  ]...)

  # Teams that are managed here may not exist yet.
  unmanaged_reviewer_teams = setsubtract(flatten([for environment in local.environments : environment.reviewer_teams]), keys(local.teams))
}

# Whatever is missing yields code 404, not an error.
data "github_rest_api" "environment" {
  for_each = local.environments

  endpoint = each.value.endpoint
}

data "github_rest_api" "deployment_policies" {
  for_each = { for key, environment in local.environments : key => environment if environment.restrict_deployment_refs }

  endpoint = "${each.value.endpoint}/deployment-branch-policies?per_page=100"
}

data "github_rest_api" "environment_variable" {
  for_each = local.environment_variables

  endpoint = "${local.environments[each.value.environment].endpoint}/variables/${each.value.variable}"
}

data "github_rest_api" "reviewer_user" {
  for_each = toset(flatten([for environment in local.environments : environment.reviewer_users]))

  endpoint = "users/${each.key}"

  lifecycle {
    postcondition {
      condition     = self.code == 200
      error_message = "reviewer_users lists ${each.key}, but GitHub has no such user."
    }
  }
}

data "github_rest_api" "reviewer_team" {
  for_each = local.unmanaged_reviewer_teams

  endpoint = "orgs/${var.owner}/teams/${local.team_slugs[each.key]}"

  lifecycle {
    postcondition {
      condition     = self.code == 200
      error_message = "reviewer_teams lists ${each.key}, but ${var.owner} has no such team, or the token can't see it. Only organizations have teams."
    }
  }
}

# A new repository's default branch is only known once it is created. Its attribute on
# the resource is deprecated.
data "github_repository" "created" {
  for_each = toset([
    for name, settings in local.repositories : name if length(settings.environments) > 0 && data.github_repository.existing[name].repo_id == null
  ])

  full_name = module.repositories[each.key].full_name
}

locals {
  default_branches = merge(
    { for name, repository in data.github_repository.existing : name => repository.default_branch if repository.repo_id != null },
    { for name, repository in data.github_repository.created : name => repository.default_branch },
  )

  # IDs by type and name, such as branch:main.
  existing_deployment_policies = {
    for key, response in data.github_rest_api.deployment_policies : key => {
      for policy in response.code == 200 ? jsondecode(response.body).branch_policies : [] :
      "${try(policy.type, "branch")}:${policy.name}" => policy.id
    }
  }

  # setproduct() gives nothing for a new repository, whose default branch isn't known yet.
  adopted_deployment_policies = merge([
    for key, policies in local.existing_deployment_policies : {
      for pair in setproduct(
        toset(concat(
          [for pattern in local.environments[key].deployment_branch_patterns : "branch:${pattern}"],
          [for pattern in local.environments[key].deployment_tag_patterns : "tag:${pattern}"],
        )),
        keys(policies),
      ) : "${key}|${pair[0]}" => { environment = key, policy = pair[0], id = policies[pair[1]] }
      if pair[1] == (pair[0] == "branch:~DEFAULT_BRANCH" ? "branch:${local.default_branches[local.environments[key].repository]}" : pair[0])
    }
  ]...)
}

import {
  for_each = toset([for key, response in data.github_rest_api.environment : key if response.code == 200])
  to       = module.environments[each.key].github_repository_environment.this
  id       = local.environments[each.key].import_id
}

import {
  for_each = local.adopted_deployment_policies
  to       = module.environments[each.value.environment].github_repository_environment_deployment_policy.this[each.value.policy]
  id       = "${local.environments[each.value.environment].import_id}:${each.value.id}"
}

import {
  for_each = { for key, response in data.github_rest_api.environment_variable : key => local.environment_variables[key] if response.code == 200 }
  to       = module.environments[each.value.environment].github_actions_environment_variable.this[each.value.variable]
  id       = "${local.environments[each.value.environment].import_id}:${each.value.variable}"
}

module "environments" {
  source   = "./modules/environment"
  for_each = local.environments

  repository     = local.repository_names[each.value.repository]
  default_branch = local.default_branches[each.value.repository]
  name           = each.value.name

  existing_deployment_policies = try(keys(local.existing_deployment_policies[each.key]), [])

  restrict_deployment_refs   = each.value.restrict_deployment_refs
  deployment_branch_patterns = each.value.deployment_branch_patterns
  deployment_tag_patterns    = each.value.deployment_tag_patterns
  reviewer_user_ids          = [for login in each.value.reviewer_users : jsondecode(data.github_rest_api.reviewer_user[login].body).id]
  reviewer_team_ids = [
    for team in each.value.reviewer_teams :
    contains(keys(local.teams), team) ? module.organization[0].team_ids[team] : jsondecode(data.github_rest_api.reviewer_team[team].body).id
  ]
  prevent_self_review = each.value.prevent_self_review
  can_admins_bypass   = each.value.can_admins_bypass
  wait_timer          = each.value.wait_timer
  variables           = each.value.variables

  # A reviewer needs access to the repository first.
  depends_on = [module.organization]
}
