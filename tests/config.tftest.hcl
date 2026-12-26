# Plan-only tests of the YAML configuration with a mocked provider: nothing
# contacts GitHub or runs gh.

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

variables {
  owner = "my-org"
  # Whichever workspace is selected while testing.
  workspace         = "default"
  organization_file = "tests/fixtures/does-not-exist.yml"
  repositories_path = "tests/fixtures/valid"
}

run "load_repositories" {
  command = plan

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
    error_message = "Every YAML file must become a repository named after the file."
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

run "reject_unknown_settings" {
  command = plan

  variables {
    repositories_path = "tests/fixtures/unknown-setting"
  }

  override_data {
    target = data.github_repository.existing
    values = { repo_id = null, visibility = null, topics = null }
  }

  expect_failures = [data.github_repository.existing["typo"]]
}

run "reject_missing_directory" {
  command = plan

  variables {
    repositories_path = "tests/fixtures/does-not-exist"
  }

  expect_failures = [output.repositories]
}

run "organization_is_opt_in" {
  command = plan

  override_data {
    target = data.github_repository.existing
    values = { repo_id = null, visibility = null, topics = null }
  }

  variables {
    repositories_path = "tests/fixtures/owners/other-org/repos"
  }

  assert {
    condition     = output.organization == null && length(data.github_rest_api.organization) == 0 && length(data.github_rest_api.members) == 0
    error_message = "Without an organization file, no organization may be looked up or managed."
  }
}

run "organization_without_repositories" {
  command = plan

  variables {
    repositories_path = "tests/fixtures/does-not-exist"
    organization_file = "tests/fixtures/organization/minimal.yml"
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
  expect_failures = [check.organization_has_repository_files]

  assert {
    condition     = output.organization.login == "my-org" && length(output.repositories) == 0
    error_message = "An organization can be managed without managing any of its repositories."
  }
}

run "named_workspace_selects_owner" {
  command = plan

  variables {
    workspace   = "other-org"
    owners_path = "tests/fixtures/owners"
  }

  override_data {
    target = data.github_repository.existing["managed"]
    values = { repo_id = null, visibility = null, topics = null }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"other-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"free\"}}" }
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
    values = { id = "other-org:alice" }
  }

  override_resource {
    target = module.organization[0].github_membership.this["bob"]
    values = { id = "other-org:bob" }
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
    condition     = local.owner == "other-org" && toset(keys(output.repositories)) == toset(["managed"])
    error_message = "A named workspace must manage the owner it is named after, from that owner's directory."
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
    repositories_path = "tests/fixtures/does-not-exist"
    organization_file = "tests/fixtures/organization/unknown-setting.yml"
  }

  override_data {
    target = data.github_rest_api.team["platform"]
    values = { code = 404, body = "{}" }
  }

  expect_failures = [data.github_rest_api.organization[0], check.organization_has_repository_files]
}

run "reject_owner_that_is_no_organization" {
  command = plan

  variables {
    repositories_path = "tests/fixtures/does-not-exist"
    organization_file = "tests/fixtures/organization/minimal.yml"
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_rest_api.organization[0], check.organization_has_repository_files]
}

run "reject_repository_actions_in_restricted_organization" {
  command = plan

  variables {
    repositories_path = "tests/fixtures/repository-actions"
    organization_file = "tests/fixtures/organization/minimal.yml"
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_repository.existing["own-list"], data.github_rest_api.organization[0]]
}
