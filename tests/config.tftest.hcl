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

# An organization on GitHub Free with two owners, unless a test says otherwise.
override_data {
  target = data.github_rest_api.organization[0]
  values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"free\"}}" }
}

override_data {
  target = data.github_rest_api.members["admin"]
  values = { body = jsonencode([{ login = "alice" }, { login = "carol" }]) }
}

# From the defaults.*.auto.tfvars files.
variable "repository_defaults" {
  type = any
}

variable "environment_defaults" {
  type = any
}

variable "organization_defaults" {
  type = any
}

variable "private_repository_defaults" {
  type = any
}

variable "free_private_repository_defaults" {
  type = any
}

variable "free_organization_defaults" {
  type = any
}

variables {
  owner        = "my-org"
  subscription = "free"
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
    subscription = "pro" # GitHub Free has no rulesets for private repositories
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
    target = module.repositories["adopted"].github_repository_ruleset.protect_main[0]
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

run "archive_unless_turned_off" {
  command = plan

  variables {
    repositories = {
      default    = { visibility = "public" }
      disposable = { visibility = "public", archive_on_destroy = false }
    }
  }

  assert {
    condition     = output.repositories["default"].archive_on_destroy && !output.repositories["disposable"].archive_on_destroy
    error_message = "A repository must be archived instead of deleted, unless its own settings say otherwise."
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
    error_message = "A setting in repository_defaults must not be optional() in config.tf, or leaving it out of defaults.repository.auto.tfvars goes unnoticed."
  }

  assert {
    condition     = alltrue([for name in keys(var.environment_defaults) : !can(regex("(?m)^\\s*${name}\\s*=\\s*optional\\(", file("config.tf")))])
    error_message = "A setting in environment_defaults must not be optional() in config.tf, or leaving it out of defaults.environment.auto.tfvars goes unnoticed."
  }

  assert {
    condition     = alltrue([for name in keys(var.organization_defaults) : !can(regex("(?m)^\\s*${name}\\s*=\\s*optional\\(", file("organization.tf")))])
    error_message = "A setting in organization_defaults must not be optional() in organization.tf, or leaving it out of defaults.organization.auto.tfvars goes unnoticed."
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
      warn                          = { two_factor = false }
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
    condition     = join(", ", local.unknown_organization_settings) == "two_factor, warn.two_factor, teams.platform.member"
    error_message = "Only the misspelled settings must be reported."
  }
}

# Two-factor authentication isn't required here, and hiding that keeps the other warnings.
run "hide_one_organization_warning" {
  command = plan

  variables {
    organization = {
      default_repository_permission = "none"
      warn                          = { two_factor_required = false }
    }
    repositories = { my-repo = { visibility = "public" } }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": false, \"plan\": {\"name\": \"free\"}}" }
  }

  assert {
    condition     = local.organization_settings.warn == merge(var.organization_defaults.warn, { two_factor_required = false })
    error_message = "Setting one warning must keep the defaults of the others."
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

run "reject_repository_prs_by_actions_without_organization" {
  command = plan

  variables {
    repositories = {
      inherits = { visibility = "public" }
      releases = { visibility = "public", allow_actions_to_create_and_approve_prs = true }
    }
    organization = { default_repository_permission = "none" }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_repository.existing["releases"], data.github_rest_api.organization[0]]
}

run "repository_prs_by_actions_with_organization" {
  command = plan

  variables {
    subscription = "team"
    repositories = {
      inherits = { visibility = "public" }
      releases = { visibility = "public", allow_actions_to_create_and_approve_prs = true }
    }
    organization = { default_repository_permission = "none", allow_actions_to_create_and_approve_prs = true }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"team\"}}" }
  }

  assert {
    condition     = output.organization.allows_actions_to_create_and_approve_prs && local.repositories["releases"].allow_actions_to_create_and_approve_prs && !local.repositories["inherits"].allow_actions_to_create_and_approve_prs
    error_message = "Once the organization allows it, each repository must still opt in."
  }
}

run "reject_missing_subscription" {
  command = plan

  variables {
    subscription = null
    repositories = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.subscription]
}

run "reject_unknown_subscription" {
  command = plan

  variables {
    subscription = "business"
    repositories = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.subscription]
}

run "reject_pro_organization" {
  command = plan

  variables {
    subscription = "pro"
    organization = { default_repository_permission = "none" }
    repositories = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.subscription]
}

run "defaults_on_free" {
  command = plan

  variables {
    repositories = {
      open     = { visibility = "public" }
      closed   = { visibility = "private" }
      internal = { visibility = "internal" }
    }
  }

  assert {
    condition     = alltrue([for name, value in var.repository_defaults : local.repositories["open"][name] == value if can(tobool(value))])
    error_message = "A public repository gets the full defaults on every plan."
  }

  assert {
    condition = alltrue(flatten([
      for repository in ["closed", "internal"] : [
        for name, value in merge(var.private_repository_defaults, var.free_private_repository_defaults) : jsonencode(local.repositories[repository][name]) == jsonencode(value)
      ]
    ]))
    error_message = "On GitHub Free, a private repository gets no features that are for public repositories only."
  }

  assert {
    condition     = local.repositories["closed"].dismiss_stale_reviews_on_push && local.repositories["closed"].restrict_actions_to_verified && local.repositories["closed"].enable_immutable_releases
    error_message = "A private repository keeps the other defaults."
  }

  assert {
    condition     = output.repositories["closed"].default_branch_ruleset_id == null
    error_message = "On GitHub Free, a private repository gets no ruleset."
  }
}

run "defaults_on_paid_plans" {
  command = plan

  variables {
    subscription = "enterprise"
    repositories = {
      open   = { visibility = "public" }
      closed = { visibility = "private" }
    }
  }

  assert {
    condition     = alltrue([for name, value in var.repository_defaults : local.repositories["open"][name] == value if can(tobool(value))])
    error_message = "A public repository gets the full defaults on every plan."
  }

  assert {
    condition     = alltrue([for name, value in var.free_private_repository_defaults : local.repositories["closed"][name] if can(tobool(value))])
    error_message = "A paid plan has rulesets and auto-merge for private repositories."
  }

  assert {
    condition     = alltrue([for name in keys(var.private_repository_defaults) : !local.repositories["closed"][name]])
    error_message = "Paid add-ons are opt-in for private repositories."
  }
}

run "opt_in_to_paid_add_ons" {
  command = plan

  variables {
    subscription         = "team"
    repository_overrides = { enable_secret_scanning = true }
    repositories = {
      inherits = { visibility = "private" }
      own      = { visibility = "private", enable_codeql_default_setup = true }
    }
  }

  assert {
    condition     = local.repositories["inherits"].enable_secret_scanning && !local.repositories["inherits"].enable_codeql_default_setup && local.repositories["own"].enable_codeql_default_setup
    error_message = "The owner's settings must win over the exceptions for private repositories."
  }
}

run "override_merge_methods" {
  command = plan

  variables {
    repository_overrides = { allow_rebase_merge = true }
    repositories = {
      inherits = { visibility = "public" }
      own      = { visibility = "public", allow_rebase_merge = false }
    }
  }

  assert {
    condition     = local.repositories["inherits"].allow_rebase_merge && !local.repositories["own"].allow_rebase_merge
    error_message = "A repository's own merge methods must win over repository_overrides."
  }
}

run "reject_unavailable_settings_on_free" {
  command = plan

  variables {
    repository_overrides = { allow_auto_merge = true }
    repositories = {
      closed = { visibility = "private", protect_default_branch = true }
      open   = { visibility = "public" }
    }
  }

  expect_failures = [data.github_repository.existing["closed"]]

  assert {
    condition     = toset(local.unavailable_repository_settings["closed"]) == toset(["allow_auto_merge", "protect_default_branch"]) && length(local.unavailable_repository_settings["open"]) == 0
    error_message = "Only what GitHub Free doesn't offer must be reported."
  }
}

run "reject_ruleset_id_without_ruleset" {
  command = plan

  variables {
    repositories = {
      closed = { visibility = "private", existing_ruleset_id = 12345678 }
    }
  }

  expect_failures = [data.github_repository.existing["closed"]]
}

run "reject_ruleset_id_in_exceptions" {
  command = plan

  variables {
    private_repository_defaults      = merge(var.private_repository_defaults, { existing_ruleset_id = 1 })
    free_private_repository_defaults = merge(var.free_private_repository_defaults, { visibility = "public" })
    repositories                     = { my-repo = { visibility = "public" } }
  }

  expect_failures = [var.private_repository_defaults, var.free_private_repository_defaults]
}

run "organization_rulesets_on_team" {
  command = plan

  variables {
    subscription = "team"
    organization = { default_repository_permission = "none" }
    repositories = { my-repo = { visibility = "public" } }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"team\"}}" }
  }

  assert {
    condition     = local.organization_settings.protect_default_branches && local.organization_settings.protect_release_tags
    error_message = "Paid plans get the organization rulesets by default."
  }
}

run "no_organization_rulesets_on_free" {
  command = plan

  variables {
    organization = { default_repository_permission = "none" }
    repositories = { my-repo = { visibility = "public" } }
  }

  assert {
    condition     = !local.organization_settings.protect_default_branches && !local.organization_settings.protect_release_tags
    error_message = "GitHub Free has no organization rulesets."
  }
}

run "warn_about_outdated_subscription" {
  command = plan

  variables {
    organization = { default_repository_permission = "none" }
    repositories = { my-repo = { visibility = "public" } }
  }

  override_data {
    target = data.github_rest_api.organization[0]
    values = { code = 200, body = "{\"id\": 1, \"login\": \"my-org\", \"billing_email\": \"billing@example.com\", \"two_factor_requirement_enabled\": true, \"plan\": {\"name\": \"team\"}}" }
  }

  expect_failures = [check.subscription_is_current]
}

run "layer_environment_settings" {
  command = plan

  variables {
    subscription         = "team"
    repository_overrides = { environments = { staging = { variables = { region = "eu" } } } }
    repositories = {
      inherits = { visibility = "public" }
      own      = { visibility = "public", environments = { production = { restrict_deployment_refs = false } } }
      closed   = { visibility = "private" }
      none     = { visibility = "private", environments = {} }
    }
  }

  assert {
    condition     = toset(keys(output.environments)) == toset(["inherits/staging", "own/production", "closed/staging"])
    error_message = "A repository inherits the environments of repository_overrides, unless it sets its own."
  }

  assert {
    condition     = local.environments["inherits/staging"].restrict_deployment_refs && !local.environments["own/production"].restrict_deployment_refs
    error_message = "The defaults must fill in what the environment doesn't set."
  }

  assert {
    condition     = !local.environments["inherits/staging"].can_admins_bypass && local.environments["closed/staging"].can_admins_bypass
    error_message = "Below Enterprise, admins can always bypass the rules in a private repository."
  }

  assert {
    condition     = local.environments["inherits/staging"].variables == { REGION = "eu" }
    error_message = "Names of variables must be upper case."
  }
}

run "reject_unknown_environment_settings" {
  command = plan

  variables {
    repositories = {
      typo = { visibility = "public", environments = { production = { reviewers = ["alice"] } } }
    }
  }

  expect_failures = [data.github_repository.existing["typo"]]

  assert {
    condition     = local.unknown_repository_settings["typo"] == toset(["environments.production.reviewers"])
    error_message = "The misspelled setting must be reported with its environment."
  }
}

run "reject_private_environments_on_free" {
  command = plan

  variables {
    repositories = {
      closed = { visibility = "private", environments = { production = {} } }
      open   = { visibility = "public", environments = { production = {} } }
    }
  }

  expect_failures = [data.github_repository.existing["closed"]]

  assert {
    condition     = local.unavailable_repository_settings["closed"] == ["environments"] && length(local.unavailable_repository_settings["open"]) == 0
    error_message = "GitHub Free only offers environments for public repositories."
  }
}

run "reject_private_reviewers_below_enterprise" {
  command = plan

  variables {
    subscription = "team"
    repositories = {
      closed = { visibility = "private", environments = { production = { reviewer_users = ["alice"], wait_timer = 0 } } }
    }
  }

  override_data {
    target = data.github_rest_api.reviewer_user["alice"]
    values = { code = 200, body = "{\"id\": 1}" }
  }

  expect_failures = [data.github_repository.existing["closed"]]

  assert {
    condition     = local.unavailable_environment_settings["closed"] == ["environments.production.reviewer_users"]
    error_message = "Only what GitHub doesn't offer must be reported."
  }
}

run "private_reviewers_on_enterprise" {
  command = plan

  variables {
    subscription = "enterprise"
    repositories = {
      closed = { visibility = "private", environments = { production = { reviewer_users = ["Alice", "alice"] } } }
    }
  }

  override_data {
    target = data.github_rest_api.reviewer_user["alice"]
    values = { code = 200, body = "{\"id\": 1}" }
  }

  assert {
    condition     = length(local.environments["closed/production"].reviewer_users) == 1 && !local.environments["closed/production"].can_admins_bypass
    error_message = "Enterprise has every protection rule for private repositories."
  }
}

run "reject_unknown_reviewers" {
  command = plan

  variables {
    repositories = {
      my-repo = { visibility = "public", environments = { production = { reviewer_users = ["nobody"], reviewer_teams = ["no-team"] } } }
    }
  }

  override_data {
    target = data.github_rest_api.reviewer_user["nobody"]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  override_data {
    target = data.github_rest_api.reviewer_team["no-team"]
    values = { code = 404, body = "{\"message\": \"Not Found\"}" }
  }

  expect_failures = [data.github_rest_api.reviewer_user["nobody"], data.github_rest_api.reviewer_team["no-team"]]
}

# platform is created in the same apply, so its ID isn't known yet.
run "teams_as_reviewers" {
  command = plan

  variables {
    organization = {
      default_repository_permission = "none"
      teams                         = { platform = { repositories = { my-repo = "pull" } } }
    }
    repositories = {
      my-repo = { visibility = "public", environments = { production = { reviewer_teams = ["platform", "Other Team"] } } }
    }
  }

  override_data {
    target = data.github_rest_api.reviewer_team["Other Team"]
    values = { code = 200, body = "{\"id\": 8}" }
  }

  assert {
    condition     = local.unmanaged_reviewer_teams == toset(["Other Team"]) && data.github_rest_api.reviewer_team["Other Team"].endpoint == "orgs/my-org/teams/other-team"
    error_message = "Only teams that aren't managed here must be looked up."
  }
}

run "adopt_environment" {
  command = plan

  variables {
    repositories = {
      my-repo = {
        visibility = "public"
        environments = {
          "eu: a/b" = {
            deployment_branch_patterns = ["~DEFAULT_BRANCH", "new", "v*"]
            deployment_tag_patterns    = ["v*"]
            variables                  = { region = "eu", new = "1" }
          }
        }
      }
    }
  }

  override_data {
    target = data.github_repository.existing["my-repo"]
    values = { repo_id = 1, visibility = "public", topics = [], default_branch = "trunk" }
  }

  override_data {
    target = data.github_rest_api.environment["my-repo/eu: a/b"]
    values = { code = 200, body = "{}" }
  }

  # A branch and a tag pattern can have the same name.
  override_data {
    target = data.github_rest_api.deployment_policies["my-repo/eu: a/b"]
    values = { code = 200, body = "{\"branch_policies\": [{\"id\": 5, \"name\": \"trunk\", \"type\": \"branch\"}, {\"id\": 6, \"name\": \"v*\", \"type\": \"tag\"}, {\"id\": 7, \"name\": \"v*\", \"type\": \"branch\"}]}" }
  }

  override_data {
    target = data.github_rest_api.environment_variable["my-repo/eu: a/b/REGION"]
    values = { code = 200, body = "{}" }
  }

  override_resource {
    target = module.repositories["my-repo"].github_repository.this
    values = { repo_id = 1, full_name = "my-org/my-repo" }
  }

  override_resource {
    target = module.environments["my-repo/eu: a/b"].github_repository_environment.this
    values = { id = "adopted" }
  }

  override_resource {
    target = module.environments["my-repo/eu: a/b"].github_repository_environment_deployment_policy.this["branch:~DEFAULT_BRANCH"]
    values = { policy_id = 5 }
  }

  override_resource {
    target = module.environments["my-repo/eu: a/b"].github_repository_environment_deployment_policy.this["branch:v*"]
    values = { policy_id = 7 }
  }

  override_resource {
    target = module.environments["my-repo/eu: a/b"].github_repository_environment_deployment_policy.this["tag:v*"]
    values = { policy_id = 6 }
  }

  override_resource {
    target = module.environments["my-repo/eu: a/b"].github_actions_environment_variable.this["REGION"]
    values = { id = "adopted" }
  }

  assert {
    condition     = data.github_rest_api.environment["my-repo/eu: a/b"].endpoint == "repos/my-org/my-repo/environments/eu%3A%20a%2Fb"
    error_message = "The name must be encoded for a URL path."
  }

  # Only an imported resource has this value while planning.
  assert {
    condition     = output.environments["my-repo/eu: a/b"].id == "adopted" && local.environments["my-repo/eu: a/b"].import_id == "my-repo:eu?? a/b"
    error_message = "An existing environment must be adopted."
  }

  assert {
    condition     = { for policy in values(local.adopted_deployment_policies) : policy.policy => policy.id } == { "branch:~DEFAULT_BRANCH" = 5, "branch:v*" = 7, "tag:v*" = 6 }
    error_message = "Existing patterns must be adopted by name and type."
  }
}
