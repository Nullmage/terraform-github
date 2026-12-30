locals {
  members = coalesce(var.members, {})

  # A listed role wins over the current one.
  roles  = merge(var.existing_members, local.members)
  owners = [for login, role in local.roles : login if role == "admin"]

  unlisted_members = setsubtract(keys(var.existing_members), keys(local.members))
}

# Destroying a membership removes the person from the organization.
resource "github_membership" "this" {
  for_each = local.members

  username = each.key
  role     = each.value
}

check "more_than_one_owner" {
  assert {
    condition     = !var.warn.single_owner || length(local.owners) > 1
    error_message = "${local.login} has only one owner (${join(", ", local.owners)}). If that account is lost, so is the organization. Add a second admin. If this is deliberate, set warn.single_owner to false."
  }
}

check "all_members_listed" {
  assert {
    condition     = var.members == null || length(local.unlisted_members) == 0
    error_message = "Members of ${local.login} that aren't listed, and are left alone: ${join(", ", local.unlisted_members)}."
  }
}
