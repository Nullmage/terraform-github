locals {
  # What the owner sets for each repository, without the hardened defaults.
  stated_repository_settings = {
    for name, settings in var.repositories : name => merge(var.repository_overrides, settings)
  }

  non_public_repositories   = [for name, settings in local.stated_repository_settings : name if try(settings.visibility, null) != "public"]
  free_private_repositories = [for name in local.non_public_repositories : name if var.subscription == "free"]

  # GitHub only offers some protection rules for them on Enterprise. On Free, they have no
  # environments at all, see free_private_repository_defaults.
  limited_environment_repositories = [for name in local.non_public_repositories : name if !contains(["free", "enterprise"], coalesce(var.subscription, "unset"))]

  # merge() ignores null.
  layered_repository_settings = {
    for name, settings in local.stated_repository_settings : name => merge(
      var.repository_defaults,
      contains(local.non_public_repositories, name) ? var.private_repository_defaults : null,
      contains(local.free_private_repositories, name) ? var.free_private_repository_defaults : null,
      settings,
    )
  }

  # The same, with the defaults of each environment filled in.
  merged_repository_settings = {
    for name, settings in local.layered_repository_settings : name => merge(
      settings,
      # try() leaves a missing or malformed environments to convert() below, which
      # rejects it.
      try({
        environments = {
          for environment, environment_settings in settings.environments : environment => merge(
            var.environment_defaults,
            contains(local.limited_environment_repositories, name) ? var.private_environment_defaults : null,
            environment_settings,
          )
        }
      }, null),
    )
  }

  # Every setting a repository may have. A new setting must also be passed to the
  # module in main.tf, and added to defaults.repository.auto.tfvars, or for an
  # environment to defaults.environment.auto.tfvars. It is only optional here if it has no
  # default there.
  repositories = {
    for name, settings in local.merged_repository_settings : name => convert(
      settings,
      object({
        existing_ruleset_id                     = optional(number)
        template_repository                     = optional(object({ owner = string, repository = string }))
        license_template                        = string
        description                             = optional(string)
        homepage_url                            = optional(string)
        topics                                  = optional(list(string))
        visibility                              = optional(string)
        is_template                             = bool
        has_issues                              = bool
        has_projects                            = bool
        has_wiki                                = bool
        has_discussions                         = bool
        protect_default_branch                  = bool
        required_status_checks                  = list(string)
        required_status_checks_integration_id   = number
        enable_secret_scanning                  = bool
        enable_private_vulnerability_reporting  = bool
        enable_codeql_default_setup             = bool
        codeql_languages                        = list(string)
        codeql_query_suite                      = string
        allow_squash_merge                      = bool
        allow_merge_commit                      = bool
        allow_rebase_merge                      = bool
        squash_merge_commit_title               = string
        squash_merge_commit_message             = string
        delete_branch_on_merge                  = bool
        allow_auto_merge                        = bool
        allow_update_branch                     = bool
        web_commit_signoff_required             = bool
        archive_on_destroy                      = bool
        required_approving_review_count         = number
        dismiss_stale_reviews_on_push           = bool
        require_last_push_approval              = bool
        required_review_thread_resolution       = bool
        require_code_owner_review               = bool
        strict_required_status_checks           = bool
        require_signed_commits                  = bool
        require_linear_history                  = bool
        require_code_scanning_results           = bool
        code_scanning_alerts_threshold          = string
        code_scanning_security_alerts_threshold = string
        protect_release_tags                    = bool
        release_tag_patterns                    = list(string)
        secret_scanning_non_provider_patterns   = optional(bool)
        restrict_actions_to_verified            = bool
        allowed_actions_patterns                = list(string)
        allow_actions_to_create_and_approve_prs = bool
        fork_pr_approval_policy                 = string
        enable_immutable_releases               = bool
        require_actions_lockfile                = bool
        environments = map(object({
          restrict_deployment_refs   = bool
          deployment_branch_patterns = list(string)
          deployment_tag_patterns    = list(string)
          reviewer_users             = list(string)
          reviewer_teams             = list(string)
          prevent_self_review        = bool
          can_admins_bypass          = bool
          wait_timer                 = number
          variables                  = map(string)
        }))
      })
    )
  }

  # What GitHub Free doesn't offer for private repositories. Rejected in main.tf.
  # jsonencode(), because [] and {} never equal a typed collection.
  unavailable_repository_settings = {
    for name, settings in local.repositories : name => [
      for key, value in var.free_private_repository_defaults : key
      if contains(local.free_private_repositories, name) && try(jsonencode(settings[key]) != jsonencode(value), false)
    ]
  }

  # What GitHub only offers for private repositories on Enterprise. Rejected in main.tf.
  unavailable_environment_settings = {
    for name, settings in local.repositories : name => flatten([
      for environment, environment_settings in settings.environments : [
        for key, value in var.private_environment_defaults : "environments.${environment}.${key}"
        if contains(local.limited_environment_repositories, name) && try(jsonencode(environment_settings[key]) != jsonencode(value), false)
      ]
    ])
  }

  # convert() drops these without an error. Rejected in main.tf.
  unknown_repository_settings = {
    for name, settings in local.merged_repository_settings :
    name => setunion(
      setsubtract(keys(settings), keys(local.repositories[name])),
      flatten([
        for environment, environment_settings in settings.environments : [
          for key in setsubtract(keys(environment_settings), keys(local.repositories[name].environments[environment])) : "environments.${environment}.${key}"
        ]
      ]),
    )
  }
}
