# Plan-only tests of modules/repository with a mocked provider: nothing contacts
# GitHub or runs gh.

mock_provider "github" {}

variables {
  name       = "my-repo"
  visibility = "private"
  existing = {
    description  = "Existing description"
    homepage_url = "https://example.com"
    topics       = ["existing"]
    visibility   = "private"
  }
}

run "create_missing_repository" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    existing   = null
    visibility = "public"
  }

  assert {
    condition     = github_repository.this.visibility == "public" && github_repository.this.auto_init
    error_message = "A missing repository must be created with the stated visibility."
  }

  assert {
    condition     = github_repository.this.license_template == "mit"
    error_message = "A new repository gets the MIT licence by default."
  }
}

run "create_without_license" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    existing         = null
    license_template = null
  }

  assert {
    condition     = github_repository.this.license_template == null
    error_message = "license_template = null must mean no licence."
  }
}

run "visibility_must_be_filled_in" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = ""
  }

  expect_failures = [var.visibility]
}

run "visibility_must_be_set" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = null
  }

  expect_failures = [var.visibility]
}

run "null_means_default" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    has_issues       = null
    has_wiki         = null
    codeql_languages = null
  }

  assert {
    condition     = github_repository.this.has_issues && !github_repository.this.has_wiki
    error_message = "null must select the variable's default."
  }

  assert {
    condition     = join(",", var.codeql_languages) == "actions"
    error_message = "null must keep the default languages."
  }
}

# Nothing may be assumed about the repository's CI.
run "generic_defaults" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = length(one(github_repository_ruleset.protect_main.rules).required_status_checks) == 0
    error_message = "No status check may be required by default."
  }

  assert {
    condition     = one(github_actions_repository_permissions.this).allowed_actions == "selected" && length(one(one(github_actions_repository_permissions.this).allowed_actions_config).patterns_allowed) == 0
    error_message = "Actions must be restricted, without exceptions, by default."
  }
}

run "required_status_checks" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    required_status_checks = ["test"]
  }

  assert {
    condition     = one(one(github_repository_ruleset.protect_main.rules).required_status_checks).strict_required_status_checks_policy
    error_message = "Required checks must run against the latest base branch."
  }

  assert {
    condition     = one(one(one(github_repository_ruleset.protect_main.rules).required_status_checks).required_check).context == "test" && one(one(one(github_repository_ruleset.protect_main.rules).required_status_checks).required_check).integration_id == 15368
    error_message = "The listed checks must be required, from GitHub Actions."
  }
}

run "adopt_keeps_unset_descriptive_settings" {
  command = plan

  module {
    source = "./modules/repository"
  }

  assert {
    condition     = github_repository.this.visibility == "private"
    error_message = "Adoption must not change the stated visibility."
  }

  assert {
    condition     = github_repository.this.description == "Existing description" && github_repository.this.homepage_url == "https://example.com"
    error_message = "Unset description and homepage_url must keep the current ones."
  }

  assert {
    condition     = tolist(github_repository.this.topics) == tolist(["existing"])
    error_message = "Unset topics must keep the current ones."
  }
}

run "adopt_clears_empty_descriptive_settings" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    description  = ""
    homepage_url = ""
    topics       = []
  }

  assert {
    condition     = github_repository.this.description == "" && github_repository.this.homepage_url == ""
    error_message = "An empty string must clear description and homepage_url."
  }

  assert {
    condition     = length(github_repository.this.topics) == 0
    error_message = "An empty list must clear the topics."
  }
}

run "warn_when_made_public" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    visibility = "public"
  }

  expect_failures = [check.not_made_public]
}

run "organization_restricts_actions" {
  command = plan

  module {
    source = "./modules/repository"
  }

  variables {
    organization_restricts_actions = true
  }

  assert {
    condition     = length(github_actions_repository_permissions.this) == 0 && github_workflow_repository_permissions.this.default_workflow_permissions == "read"
    error_message = "Only the allowed actions must be left to the organization."
  }
}
