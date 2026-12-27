# Plan-only tests of the root module's configuration with a mocked provider:
# nothing contacts GitHub or runs gh.

mock_provider "github" {
  mock_data "github_rest_api" {
    defaults = { body = "[]", headers = "{}" }
  }
}

# Every resource that is imported needs an override; without it the test fails.
override_resource {
  target = module.organization[0].github_organization_settings.this
  values = { id = "1" }
}

override_resource {
  target = module.organization[0].github_actions_organization_permissions.this
  values = { id = "my-org" }
}

override_resource {
  target = module.organization[0].github_actions_organization_workflow_permissions.this
  values = { id = "my-org" }
}

# No repository exists yet, unless a test says otherwise.
override_data {
  target = data.github_repository.existing
  values = { repo_id = null, visibility = null, topics = null }
}

# From defaults.auto.tfvars.
variable "repository_defaults" {
  type = any
}

variable "organization_defaults" {
  type = any
}

variables {
  owner = "my-org"
  # Whichever workspace is selected while testing.
  workspace = "my-org"
  # Whatever a local *.auto.tfvars contains.
  repositories         = {}
  repository_overrides = {}
  organization         = null
}

run "load_repositories" {
  command = plan

  variables {
    repositories = {
      adopted = {
        visibility          = "private"
        existing_ruleset_id = 12345678
        has_wiki            = true
      }
      created = {
        visibility       = "public"
        license_template = null
      }
    }
  }

  override_data {
    target = data.github_repository.existing["adopted"]
    values = { repo_id = 1, visibility = "private", topics = ["existing"] }
  }

  override_data {
    target = data.github_repository.existing["created"]
    values = { repo_id = null, visibility = null, topics = null }
  }

  override_resource {
    target = module.repositories["adopted"].github_repository.this
    values = { repo_id = 1, full_name = "my-org/adopted" }
  }

  override_resource {
    target = module.repositories["adopted"].github_repository_ruleset.protect_main
    values = { ruleset_id = 12345678 }
  }

  # Only an imported resource has these values while planning.
  assert {
    condition     = output.repositories["adopted"].full_name == "my-org/adopted" && output.repositories["adopted"].default_branch_ruleset_id == 12345678
    error_message = "An existing repository and its ruleset must be adopted."
  }

  assert {
    condition     = toset(keys(output.repositories)) == toset(["adopted", "created"])
    error_message = "Every entry must become a repository."
  }

  assert {
    condition     = local.repositories["adopted"].has_wiki && local.repositories["adopted"].license_template == "mit"
    error_message = "Stated settings must be used, and unset ones filled in."
  }

  assert {
    condition     = local.repositories["created"].license_template == null
    error_message = "An explicit null must not be replaced by the default."
  }
}

run "layer_repository_settings" {
  command = plan

  variables {
    repository_defaults = merge(var.repository_defaults, { has_projects = false, has_wiki = false })
    repository_overrides = {
      has_wiki               = true
      license_template       = "apache-2.0"
      required_status_checks = ["build", "test"]
    }
    repositories = {
      inherits  = { visibility = "public" }
      overrides = { visibility = "public", has_wiki = false, required_status_checks = ["lint"] }
      resets    = { visibility = "public", license_template = null }
    }
  }

  assert {
    condition     = local.repositories["inherits"].has_wiki && local.repositories["inherits"].license_template == "apache-2.0" && length(local.repositories["inherits"].required_status_checks) == 2
    error_message = "A repository must inherit the settings it doesn't set."
  }

  assert {
    condition     = !local.repositories["overrides"].has_wiki && join(",", local.repositories["overrides"].required_status_checks) == "lint"
    error_message = "A repository's own settings must win, and lists must be replaced instead of combined."
  }

  assert {
    condition     = !local.repositories["inherits"].has_projects && local.repositories["inherits"].enable_secret_scanning
    error_message = "Hardened defaults must fill in what neither the owner nor the repository sets."
  }

  assert {
    condition     = local.repositories["resets"].license_template == null
    error_message = "An explicit null must win over the defaults."
  }
}

run "reject_unknown_settings" {
  command = plan

  variables {
    repositories = {
      typo = { visibility = "private", has_wikis = true }
    }
  }

  expect_failures = [data.github_repository.existing["typo"]]

  assert {
    condition     = local.unknown_repository_settings["typo"] == toset(["has_wikis"])
    error_message = "Only the misspelled setting must be reported."
  }
}

run "reject_unknown_repository_overrides" {
  command = plan

  variables {
    repository_overrides = { has_wikis = true }
    repositories = {
      inherits = { visibility = "private" }
    }
  }

  expect_failures = [data.github_repository.existing["inherits"]]
}

run "reject_unknown_defaults" {
  command = plan

  variables {
    repository_defaults   = merge(var.repository_defaults, { has_wikis = true })
    organization_defaults = merge(var.organization_defaults, { two_factor = true })
    repositories          = { my-repo = { visibility = "public" } }
    organization          = { default_repository_permission = "none" }
  }

  expect_failures = [data.github_repository.existing["my-repo"], data.github_rest_api.organization[0]]
}

# A missing default is a type error, which expect_failures can't catch. So this checks
# what causes that error: a setting with a default must not be optional in the type.
run "defaults_are_required" {
  command = plan

  variables {
    repositories = { my-repo = { visibility = "public" } }
  }

  assert {
    condition     = alltrue([for name in keys(var.repository_defaults) : !can(regex("(?m)^\\s*${name}\\s*=\\s*optional\\(", file("config.tf")))])
    error_message = "A setting in repository_defaults must not be optional() in config.tf, or leaving it out of defaults.auto.tfvars goes unnoticed."
  }

  assert {
    condition     = alltrue([for name in keys(var.organization_defaults) : !can(regex("(?m)^\\s*${name}\\s*=\\s*optional\\(", file("organization.tf")))])
    error_message = "A setting in organization_defaults must not be optional() in organization.tf, or leaving it out of defaults.auto.tfvars goes unnoticed."
  }
}

run "reject_visibility_in_defaults" {
  command = plan

  variables {
    repository_defaults = merge(var.repository_defaults, { visibility = "public" })
    repositories        = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.repository_defaults]
}

run "reject_visibility_in_overrides" {
  command = plan

  variables {
    repositories         = { my-repo = { visibility = "public" } }
    repository_overrides = { visibility = "public" }
  }

  expect_failures = [var.repository_overrides]
}

run "reject_ruleset_in_overrides" {
  command = plan

  variables {
    repositories         = { my-repo = { visibility = "public" } }
    repository_overrides = { existing_ruleset_id = 12345678 }
  }

  expect_failures = [var.repository_overrides]
}

run "reject_no_repositories" {
  command = plan

  expect_failures = [var.repositories]
}

run "reject_missing_owner_file" {
  command = plan

  variables {
    owner = null
  }

  expect_failures = [var.owner]
}

run "reject_workspace_of_another_owner" {
  command = plan

  variables {
    workspace    = "other-org"
    repositories = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.owner]
}

run "reject_default_workspace" {
  command = plan

  variables {
    workspace    = "default"
    repositories = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.owner]
}

run "organization_is_opt_in" {
  command = plan

  variables {
    repositories = {
      managed = { visibility = "public" }
    }
  }

  assert {
    condition     = output.organization == null && length(data.github_rest_api.organization) == 0 && length(data.github_rest_api.members) == 0
    error_message = "Unless it is set, no organization may be looked up or managed."
  }
}

run "organization_without_repositories" {
  command = plan

  variables {
    organization = { default_repository_permission = "none" }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"free\"}}" }
  }

  override_data {
    target = data.github_rest_api.members["admin"]
    values = { body = jsonencode([{ login = "alice" }, { login = "carol" }]) }
  }

  # Only a warning.
  expect_failures = [check.organization_has_repositories]

  assert {
    condition     = output.organization.login == "my-org" && length(output.repositories) == 0
    error_message = "An organization can be managed without managing any of its repositories."
  }
}

run "load_organization" {
  command = plan

  variables {
    organization = {
      default_repository_permission = "none"
      members = {
        Alice = "admin"
        bob   = "admin"
      }
      teams = {
        "Platform Team" = {
          members      = ["Bob"]
          maintainers  = ["ALICE"]
          repositories = { managed = "push" }
        }
        new-team = { description = "Doesn't exist yet" }
      }
    }
    repositories = {
      managed = { visibility = "public" }
    }
  }

  override_data {
    target = data.github_repository.existing["managed"]
    values = { repo_id = null, visibility = null, topics = null }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"free\"}}" }
  }

  override_data {
    target = data.github_rest_api.members["admin"]
    values = { body = jsonencode([{ login = "Alice" }]) }
  }

  # Bob is on the second page.
  override_data {
    target = data.github_rest_api.members["member"]
    values = {
      body    = "[]"
      headers = jsonencode({ Link = ["<https://api.github.com/organizations/1/members?per_page=100&page=2>; rel=\"next\", <https://api.github.com/organizations/1/members?per_page=100&page=2>; rel=\"last\""] })
    }
  }

  override_data {
    target = data.github_rest_api.more_members["member/2"]
    values = { body = jsonencode([{ login = "Bob" }]) }
  }

  override_data {
    target = data.github_rest_api.team["Platform Team"]
    values = { code = 200, body = "{\"id\": 7, \"name\": \"Platform Team\", \"description\": \"Existing description\", \"privacy\": \"secret\"}" }
  }

  override_data {
    target = data.github_rest_api.team["new-team"]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  override_data {
    target = data.github_rest_api.team_repository["Platform Team/managed"]
    values = { code = 404, body = "" }
  }

  override_resource {
    target = module.organization[0].github_team.this["Platform Team"]
    values = { slug = "platform-team" }
  }

  override_resource {
    target = module.organization[0].github_membership.this["alice"]
    values = { id = "my-org:alice" }
  }

  override_resource {
    target = module.organization[0].github_membership.this["bob"]
    values = { id = "my-org:bob" }
  }

  override_resource {
    target = module.organization[0].github_team_members.this["Platform Team"]
    values = { id = "7" }
  }

  assert {
    condition     = local.organization_restricts_actions
    error_message = "An organization restricts actions unless it opts out."
  }

  assert {
    condition     = toset(keys(output.repositories)) == toset(["managed"])
    error_message = "Repositories must be managed next to the organization."
  }

  assert {
    condition     = toset(keys(local.organization_members)) == toset(["alice", "bob"])
    error_message = "Logins must be lower case."
  }

  # Only an imported resource has this value while planning.
  assert {
    condition     = output.organization.team_slugs["Platform Team"] == "platform-team"
    error_message = "An existing team must be adopted."
  }

  assert {
    condition     = local.team_slugs["Platform Team"] == "platform-team" && toset(keys(local.existing_teams)) == toset(["Platform Team"])
    error_message = "Teams must be looked up by slug, and a missing one must be created."
  }
}

run "reject_unknown_organization_settings" {
  command = plan

  variables {
    organization = {
      default_repository_permission = "none"
      two_factor                    = true
      teams = {
        platform = { member = ["alice"] }
      }
    }
  }

  override_data {
    target = data.github_rest_api.team["platform"]
    values = { code = 404, body = "{}" }
  }

  expect_failures = [data.github_rest_api.organization[0], check.organization_has_repositories]

  assert {
    condition     = join(", ", local.unknown_organization_settings) == "two_factor, teams.platform.member"
    error_message = "Only the misspelled settings must be reported."
  }
}

run "reject_owner_that_is_no_organization" {
  command = plan

  variables {
    organization = { default_repository_permission = "none" }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_rest_api.organization[0], check.organization_has_repositories]
}

run "reject_repository_actions_in_restricted_organization" {
  command = plan

  variables {
    repositories = {
      own-list = { visibility = "public", allowed_actions_patterns = ["my-org/my-action@*"] }
    }
    organization = { default_repository_permission = "none" }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_repository.existing["own-list"], data.github_rest_api.organization[0]]
}
