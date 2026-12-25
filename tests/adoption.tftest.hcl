# Plan-only tests with a mocked provider: nothing contacts GitHub or runs gh.
# Run in the default workspace, which must match repository_name.
#
# Not covered: keeping description and homepage_url on adoption. The provider
# doesn't mark them as computed in the data source, so they can't be mocked.

mock_provider "github" {}

variables {
  owner           = "my-org"
  repository_name = "default"
  visibility      = "private"
}

run "create_missing_repository" {
  command = plan

  variables {
    visibility = "public"
  }

  override_data {
    target = data.github_repository.existing
    values = { repo_id = null, visibility = null, topics = null }
  }

  assert {
    condition     = github_repository.this.visibility == "public" && github_repository.this.auto_init
    error_message = "A missing repository must be created with the stated visibility."
  }
}

run "visibility_must_be_filled_in" {
  command = plan

  variables {
    visibility = ""
  }

  expect_failures = [var.visibility]
}

run "adopt_keeps_unset_topics" {
  command = plan

  override_data {
    target = data.github_repository.existing
    values = { repo_id = 1, visibility = "private", topics = ["existing"] }
  }

  override_resource {
    target = github_repository.this
    values = { repo_id = 1, full_name = "my-org/default" }
  }

  assert {
    condition     = github_repository.this.visibility == "private"
    error_message = "Adoption must not change the stated visibility."
  }

  assert {
    condition     = tolist(github_repository.this.topics) == tolist(["existing"])
    error_message = "Unset topics must keep the current ones."
  }
}

run "adopt_clears_empty_topics" {
  command = plan

  variables {
    topics = []
  }

  override_data {
    target = data.github_repository.existing
    values = { repo_id = 1, visibility = "private", topics = ["existing"] }
  }

  override_resource {
    target = github_repository.this
    values = { repo_id = 1, full_name = "my-org/default" }
  }

  assert {
    condition     = length(github_repository.this.topics) == 0
    error_message = "An empty list must clear the topics."
  }
}

run "warn_when_made_public" {
  command = plan

  variables {
    visibility = "public"
  }

  override_data {
    target = data.github_repository.existing
    values = { repo_id = 1, visibility = "private" }
  }

  override_resource {
    target = github_repository.this
    values = { repo_id = 1, full_name = "my-org/default" }
  }

  expect_failures = [check.not_made_public]
}
