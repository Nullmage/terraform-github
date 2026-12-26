# The organization is described by one YAML file, local.organization_path. Without
# that file nothing here is looked up or managed.
locals {
  manage_organization = fileexists("${path.root}/${local.organization_path}")

  # null without a file, which merge() ignores.
  organization_file_settings = local.manage_organization ? yamldecode(file("${path.root}/${local.organization_path}")) : null

  # Every setting the file may contain. null means the default in
  # modules/organization/variables.tf. A new setting must also be passed to the
  # module below.
  organization_defaults = {
    existing_ruleset_id                      = null
    billing_email                            = null
    name                                     = null
    description                              = null
    company                                  = null
    blog                                     = null
    email                                    = null
    location                                 = null
    twitter_username                         = null
    default_repository_permission            = null
    members_can_create_public_repositories   = null
    members_can_create_private_repositories  = null
    members_can_create_internal_repositories = null
    members_can_create_public_pages          = null
    members_can_create_private_pages         = null
    members_can_fork_private_repositories    = null
    has_organization_projects                = null
    has_repository_projects                  = null
    web_commit_signoff_required              = null
    restrict_actions_to_verified             = null
    allowed_actions_patterns                 = null
    fork_pr_approval_policy                  = null
    enable_private_secret_scanning           = null
    protect_default_branches                 = null
    protect_release_tags                     = null
    release_tag_patterns                     = null
    members                                  = null
    teams                                    = null
  }

  organization_settings = merge(local.organization_defaults, local.organization_file_settings)

  organization_restricts_actions = local.manage_organization ? module.organization[0].restricts_actions : false

  team_defaults = {
    description  = null
    privacy      = null
    members      = null
    maintainers  = null
    repositories = null
  }

  # GitHub treats logins as case-insensitive, but the provider reads team members
  # in lower case. Any other spelling would show up as a change in every plan.
  organization_members = local.organization_settings.members == null ? null : {
    for login, role in local.organization_settings.members : lower(login) => role
  }

  # merge() ignores null and, unlike coalesce(), accepts teams with different keys.
  team_settings = {
    for name, settings in merge({}, local.organization_settings.teams) :
    name => merge(local.team_defaults, settings)
  }

  teams = {
    for name, settings in local.team_settings :
    name => merge(settings, {
      members      = [for login in coalesce(settings.members, []) : lower(login)]
      maintainers  = [for login in coalesce(settings.maintainers, []) : lower(login)]
      repositories = merge({}, settings.repositories)
    })
  }

  # Rejected below.
  unknown_organization_settings = concat(
    tolist(setsubtract(keys(local.organization_settings), keys(local.organization_defaults))),
    flatten([
      for name, settings in local.team_settings : [
        for key in setsubtract(keys(settings), keys(local.team_defaults)) : "teams.${name}.${key}"
      ]
    ]),
  )

  team_slugs = { for name in keys(local.teams) : name => replace(lower(name), "/[^a-z0-9_]+/", "-") }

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

  endpoint = "orgs/${local.owner}"

  lifecycle {
    precondition {
      condition     = length(local.unknown_organization_settings) == 0
      error_message = "Unknown settings in ${local.organization_path}: ${join(", ", local.unknown_organization_settings)}."
    }

    postcondition {
      condition     = self.code == 200
      error_message = "${local.organization_path} exists, but ${local.owner} is not an organization, or the token can't see it."
    }

    # Only organization owners see the billing email.
    postcondition {
      condition     = self.code != 200 || can(jsondecode(self.body).billing_email)
      error_message = "The token can't manage ${local.owner}. It must belong to an organization owner and have the admin:org scope."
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
  for_each = local.team_slugs

  endpoint = "orgs/${local.owner}/teams/${each.value}"
}

# Code 204 if the team has access to the repository.
data "github_rest_api" "team_repository" {
  for_each = local.team_repositories

  endpoint = "orgs/${local.owner}/teams/${local.team_slugs[each.value.team]}/repos/${local.owner}/${each.value.repository}"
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
  id       = "${local.owner}:${each.key}"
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
  repository_names = { for name, repository in module.repositories : name => basename(repository.full_name) }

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
  has_organization_projects                = local.organization_settings.has_organization_projects
  has_repository_projects                  = local.organization_settings.has_repository_projects
  web_commit_signoff_required              = local.organization_settings.web_commit_signoff_required
  restrict_actions_to_verified             = local.organization_settings.restrict_actions_to_verified
  allowed_actions_patterns                 = local.organization_settings.allowed_actions_patterns
  fork_pr_approval_policy                  = local.organization_settings.fork_pr_approval_policy
  enable_private_secret_scanning           = local.organization_settings.enable_private_secret_scanning
  protect_default_branches                 = local.organization_settings.protect_default_branches
  protect_release_tags                     = local.organization_settings.protect_release_tags
  release_tag_patterns                     = local.organization_settings.release_tag_patterns
  members                                  = local.organization_members
  teams                                    = local.teams
}
