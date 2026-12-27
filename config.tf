locals {
  # What the owner sets for each repository, without the hardened defaults.
  stated_repository_settings = {
    for name, settings in var.repositories : name => merge(var.repository_overrides, settings)
  }

  non_public_repositories   = [for name, settings in local.stated_repository_settings : name if try(settings.visibility, null) != "public"]
  free_private_repositories = [for name in local.non_public_repositories : name if var.subscription == "free"]

  # merge() ignores null.
  merged_repository_settings = {
    for name, settings in local.stated_repository_settings : name => merge(
      var.repository_defaults,
      contains(local.non_public_repositories, name) ? var.private_repository_defaults : null,
      contains(local.free_private_repositories, name) ? var.free_private_repository_defaults : null,
      settings,
    )
  }

  # Every setting a repository may have. A new setting must also be passed to the
  # module in main.tf, and added to defaults.auto.tfvars. It is only optional here if
  # it has no default there.
  repositories = {
    for name, settings in local.merged_repository_settings : name => convert(
      settings,
      object({
        existing_ruleset_id                    = optional(number)
        template_repository                    = optional(object({ owner = string, repository = string }))
        license_template                       = string
        description                            = optional(string)
        homepage_url                           = optional(string)
        topics                                 = optional(list(string))
        visibility                             = optional(string)
        is_template                            = bool
        has_issues                             = bool
        has_projects                           = bool
        has_wiki                               = bool
        has_discussions                        = bool
        protect_default_branch                 = bool
        required_status_checks                 = list(string)
        required_status_checks_integration_id  = number
        enable_secret_scanning                 = bool
        enable_private_vulnerability_reporting = bool
        enable_codeql_default_setup            = bool
        codeql_languages                       = list(string)
        allow_auto_merge                       = bool
        allow_update_branch                    = bool
        web_commit_signoff_required            = bool
        archive_on_destroy                     = bool
        required_approving_review_count        = number
        dismiss_stale_reviews_on_push          = bool
        require_last_push_approval             = bool
        required_review_thread_resolution      = bool
        require_code_owner_review              = bool
        strict_required_status_checks          = bool
        require_signed_commits                 = bool
        require_linear_history                 = bool
        require_code_scanning_results          = bool
        protect_release_tags                   = bool
        release_tag_patterns                   = list(string)
        secret_scanning_non_provider_patterns  = optional(bool)
        restrict_actions_to_verified           = bool
        allowed_actions_patterns               = list(string)
        fork_pr_approval_policy                = string
        enable_immutable_releases              = bool
        require_actions_lockfile               = bool
      })
    )
  }

  # What GitHub Free doesn't offer for private repositories. Rejected in main.tf.
  unavailable_repository_settings = {
    for name, settings in local.repositories : name => [
      for key, value in var.free_private_repository_defaults : key
      if contains(local.free_private_repositories, name) && try(settings[key] != value, false)
    ]
  }

  # convert() drops these without an error. Rejected in main.tf.
  unknown_repository_settings = {
    for name, settings in local.merged_repository_settings :
    name => setsubtract(keys(settings), keys(local.repositories[name]))
  }
}
