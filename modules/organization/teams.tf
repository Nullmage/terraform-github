locals {
  # Membership is only managed for teams that list someone.
  teams_with_members = {
    for name, team in var.teams : name => setunion(team.members, team.maintainers)
    if length(setunion(team.members, team.maintainers)) > 0
  }

  team_repositories = merge([
    for name, team in var.teams : {
      for repository, permission in team.repositories :
      "${name}/${repository}" => { team = name, repository = repository, permission = permission }
    }
  ]...)
}

# Destroying a team deletes it on GitHub.
resource "github_team" "this" {
  for_each = var.teams

  name = each.key
  # Unset keeps whatever GitHub has.
  description = each.value.description != null ? each.value.description : try(var.existing_teams[each.key].description, null)
  privacy     = each.value.privacy != null ? each.value.privacy : try(var.existing_teams[each.key].privacy, "closed")

  lifecycle {
    # Not managed here.
    ignore_changes = [notification_setting, parent_team_id]
  }
}

# Authoritative: anyone who isn't listed is removed from the team.
resource "github_team_members" "this" {
  for_each = local.teams_with_members

  team_slug = github_team.this[each.key].slug

  dynamic "members" {
    for_each = each.value
    content {
      username = members.value
      # GitHub makes every organization owner a maintainer.
      role = contains(var.teams[each.key].maintainers, members.value) || contains(local.owners, members.value) ? "maintainer" : "member"
    }
  }

  depends_on = [github_membership.this]
}

resource "github_team_repository" "this" {
  for_each = local.team_repositories

  team_id    = github_team.this[each.value.team].id
  repository = lookup(var.repository_names, each.value.repository, each.value.repository)
  permission = each.value.permission
}
