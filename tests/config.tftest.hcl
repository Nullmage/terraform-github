# Plan-only tests of the YAML configuration with a mocked provider: nothing
# contacts GitHub or runs gh.

mock_provider "github" {}

variables {
  owner             = "my-org"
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
