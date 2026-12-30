# Without var.organization, nothing here is looked up or managed.
locals {
  manage_organization = var.organization != null

  # merge() ignores null.
  merged_organization_settings = merge(
    var.organization_defaults,
    var.subscription == "free" ? var.free_organization_defaults : null,
    var.organization,
    # Combined key by key, so that setting one warning keeps the defaults of the others.
    {
      warn = merge(
        var.organization_defaults.warn,
        var.subscription == "free" ? try(var.free_organization_defaults.warn, null) : null,
        try(var.organization.warn, null),
      )
    },
  )

  # Every setting an organization may have. A new setting must also be passed to the
  # module below, and added to defaults.organization.auto.tfvars. It is only optional here
  # if it has no default there.
  organization_settings = convert(
    local.merged_organization_settings,
    object({
      existing_ruleset_id                      = optional(number)
      billing_email                            = optional(string)
      name                                     = optional(string)
      description                              = optional(string)
      company                                  = optional(string)
      blog                                     = optional(string)
      email                                    = optional(string)
      location                                 = optional(string)
      twitter_username                         = optional(string)
      default_repository_permission            = optional(string)
      members_can_create_public_repositories   = bool
      members_can_create_private_repositories  = bool
      members_can_create_internal_repositories = bool
      members_can_create_public_pages          = bool
      members_can_create_private_pages         = bool
      members_can_fork_private_repositories    = bool
      deploy_keys_enabled                      = bool
      has_organization_projects                = bool
      has_repository_projects                  = bool
      web_commit_signoff_required              = bool
      restrict_actions_to_verified             = bool
      allowed_actions_patterns                 = list(string)
      allow_actions_to_create_and_approve_prs  = bool
      fork_pr_approval_policy                  = string
      enable_private_secret_scanning           = bool
      protect_default_branches                 = bool
      protect_default_branches_except          = list(string)
      required_approving_review_count          = number
      dismiss_stale_reviews_on_push            = bool
      required_review_thread_resolution        = bool
      protect_release_tags                     = bool
      release_tag_patterns                     = list(string)
      warn = object({
        two_factor_required                = bool
        members_can_delete_repositories    = bool
        members_can_change_repo_visibility = bool
        single_owner                       = bool
      })
      members = optional(map(string))
      teams = optional(map(object({
        description  = optional(string)
        privacy      = optional(string)
        members      = optional(list(string), [])
        maintainers  = optional(list(string), [])
        repositories = optional(map(string), {})
      })), {})
    })
  )

  organization_restricts_actions = local.manage_organization ? module.organization[0].restricts_actions : false

  # GitHub treats logins as case-insensitive, but the provider reads team members
  # in lower case. Any other spelling would show up as a change in every plan.
  organization_members = local.organization_settings.members == null ? null : {
    for login, role in local.organization_settings.members : lower(login) => role
  }

  teams = {
    for name, team in local.organization_settings.teams :
    name => merge(team, {
      members     = [for login in team.members : lower(login)]
      maintainers = [for login in team.maintainers : lower(login)]
    })
  }

  # convert() drops these without an error. Rejected below.
  unknown_organization_settings = concat(
    tolist(setsubtract(keys(local.merged_organization_settings), keys(local.organization_settings))),
    [for key in setsubtract(keys(local.merged_organization_settings.warn), keys(local.organization_settings.warn)) : "warn.${key}"],
    flatten([
      for name, settings in merge({}, try(var.organization.teams, {})) : [
        for key in setsubtract(keys(settings), keys(local.organization_settings.teams[name])) : "teams.${name}.${key}"
      ]
    ]),
  )

  # Of the managed teams, and of the other teams that are reviewers.
  team_slugs = { for name in setunion(keys(local.teams), local.unmanaged_reviewer_teams) : name => replace(lower(name), "/[^a-z0-9_]+/", "-") }

  team_repositories = merge([
    for name, team in local.teams : {
      for repository in keys(team.repositories) : "${name}/${repository}" => { team = name, repository = repository }
    }
  ]...)
}

# The REST API, because data.github_organization lacks most profile fields. A
# missing organization or team yields code 404, not an error.
data "github_rest_api" "organization" {
  count = local.manage_organization ? 1 : 0

  endpoint = "orgs/${var.owner}"

  lifecycle {
    precondition {
      condition     = length(local.unknown_organization_settings) == 0
      error_message = "Unknown settings in organization or the defaults: ${join(", ", local.unknown_organization_settings)}."
    }

    postcondition {
      condition     = self.code == 200
      error_message = "organization is set, but ${var.owner} is not an organization, or the token can't see it."
    }

    # Only organization owners see the billing email.
    postcondition {
      condition     = self.code != 200 || can(jsondecode(self.body).billing_email)
      error_message = "The token can't manage ${var.owner}. It must belong to an organization owner and have the admin:org scope."
    }
  }
}

# Not data.github_organization: that also reads email addresses, which needs one
# more token scope. Owners are always needed, for team roles.
data "github_rest_api" "members" {
  for_each = toset(concat(
    local.manage_organization ? ["admin"] : [],
    local.organization_members != null ? ["member"] : [],
  ))

  endpoint = "orgs/${local.existing_organization.login}/members?role=${each.key}&per_page=100"
}

# The Link header of the first page has the number of the last one, if there are more.
data "github_rest_api" "more_members" {
  for_each = merge([
    for role, first in data.github_rest_api.members : {
      for page in range(2, try(tonumber(regex("[?&]page=(\\d+)>; rel=\"last\"", jsondecode(first.headers).Link[0])[0]), 1) + 1) :
      "${role}/${page}" => "${first.endpoint}&page=${page}"
    }
  ]...)

  endpoint = each.value
}

data "github_rest_api" "team" {
  for_each = local.teams

  endpoint = "orgs/${var.owner}/teams/${local.team_slugs[each.key]}"
}

# Code 204 if the team has access to the repository.
data "github_rest_api" "team_repository" {
  for_each = local.team_repositories

  endpoint = "orgs/${var.owner}/teams/${local.team_slugs[each.value.team]}/repos/${var.owner}/${each.value.repository}"
}

locals {
  existing_organization = one([for response in data.github_rest_api.organization : jsondecode(response.body)])

  # Keys are the role, followed by the page if it isn't the first.
  existing_members = merge([
    for key, response in merge(data.github_rest_api.members, data.github_rest_api.more_members) : {
      for user in jsondecode(response.body) : lower(user.login) => split("/", key)[0]
    }
  ]...)

  existing_teams = {
    for name, response in data.github_rest_api.team : name => jsondecode(response.body) if response.code == 200
  }
}

# A warning, not an error: nothing breaks, but the defaults may not be the right ones.
check "subscription_is_current" {
  assert {
    condition     = try(local.existing_organization.plan.name, var.subscription) == var.subscription
    error_message = "subscription is ${coalesce(var.subscription, "unset")}, but according to GitHub ${var.owner} has the plan ${try(local.existing_organization.plan.name, "unknown")}. Correct subscription in the owner's file."
  }
}

# On creation the provider doesn't send settings that are false, so what always
# exists must be imported. It also makes the plan show what really changes.
import {
  for_each = toset(local.existing_organization[*].login)
  to       = module.organization[0].github_organization_settings.this
  id       = each.key
}

import {
  for_each = toset(local.existing_organization[*].login)
  to       = module.organization[0].github_actions_organization_permissions.this
  id       = each.key
}

import {
  for_each = toset(local.existing_organization[*].login)
  to       = module.organization[0].github_actions_organization_workflow_permissions.this
  id       = each.key
}

import {
  for_each = toset([for id in local.organization_settings.existing_ruleset_id[*] : tostring(id)])
  to       = module.organization[0].github_organization_ruleset.default_branches[0]
  id       = each.key
}

import {
  for_each = toset([for login in keys(coalesce(local.organization_members, {})) : login if contains(keys(local.existing_members), login)])
  to       = module.organization[0].github_membership.this[each.key]
  id       = "${var.owner}:${each.key}"
}

import {
  for_each = local.existing_teams
  to       = module.organization[0].github_team.this[each.key]
  id       = tostring(each.value.id)
}

import {
  for_each = {
    for name, team in local.existing_teams : name => team
    if length(concat(local.teams[name].members, local.teams[name].maintainers)) > 0
  }
  to = module.organization[0].github_team_members.this[each.key]
  id = tostring(each.value.id)
}

import {
  for_each = { for key, response in data.github_rest_api.team_repository : key => local.team_repositories[key] if response.code == 204 }
  to       = module.organization[0].github_team_repository.this[each.key]
  id       = "${local.existing_teams[each.value.team].id}:${each.value.repository}"
}

module "organization" {
  source = "./modules/organization"
  count  = local.manage_organization ? 1 : 0

  # The variable's type picks the attributes the module needs.
  existing         = local.existing_organization
  existing_members = local.existing_members
  existing_teams   = local.existing_teams

  # Repositories that are managed here must exist before a team gets access.
  repository_names = local.repository_names

  billing_email                            = local.organization_settings.billing_email
  name                                     = local.organization_settings.name
  description                              = local.organization_settings.description
  company                                  = local.organization_settings.company
  blog                                     = local.organization_settings.blog
  email                                    = local.organization_settings.email
  location                                 = local.organization_settings.location
  twitter_username                         = local.organization_settings.twitter_username
  default_repository_permission            = local.organization_settings.default_repository_permission
  members_can_create_public_repositories   = local.organization_settings.members_can_create_public_repositories
  members_can_create_private_repositories  = local.organization_settings.members_can_create_private_repositories
  members_can_create_internal_repositories = local.organization_settings.members_can_create_internal_repositories
  members_can_create_public_pages          = local.organization_settings.members_can_create_public_pages
  members_can_create_private_pages         = local.organization_settings.members_can_create_private_pages
  members_can_fork_private_repositories    = local.organization_settings.members_can_fork_private_repositories
  deploy_keys_enabled                      = local.organization_settings.deploy_keys_enabled
  has_organization_projects                = local.organization_settings.has_organization_projects
  has_repository_projects                  = local.organization_settings.has_repository_projects
  web_commit_signoff_required              = local.organization_settings.web_commit_signoff_required
  restrict_actions_to_verified             = local.organization_settings.restrict_actions_to_verified
  allowed_actions_patterns                 = local.organization_settings.allowed_actions_patterns
  allow_actions_to_create_and_approve_prs  = local.organization_settings.allow_actions_to_create_and_approve_prs
  fork_pr_approval_policy                  = local.organization_settings.fork_pr_approval_policy
  enable_private_secret_scanning           = local.organization_settings.enable_private_secret_scanning
  protect_default_branches                 = local.organization_settings.protect_default_branches
  protect_default_branches_except          = local.organization_settings.protect_default_branches_except
  required_approving_review_count          = local.organization_settings.required_approving_review_count
  dismiss_stale_reviews_on_push            = local.organization_settings.dismiss_stale_reviews_on_push
  required_review_thread_resolution        = local.organization_settings.required_review_thread_resolution
  protect_release_tags                     = local.organization_settings.protect_release_tags
  release_tag_patterns                     = local.organization_settings.release_tag_patterns
  warn                                     = local.organization_settings.warn
  members                                  = local.organization_members
  teams                                    = local.teams
}
