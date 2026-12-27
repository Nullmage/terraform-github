locals {
  # Every setting a repository may have. null means the default in
  # modules/repository/variables.tf. A new setting must also be passed to the
  # module in main.tf.
  repositories = {
    for name, settings in var.repositories : name => convert(
      merge(
        # null has a meaning of its own for these two, so the module's defaults are
        # repeated here.
        {
          license_template                      = "mit"
          required_status_checks_integration_id = 15368
        },
        var.repository_defaults,
        settings,
      ),
      object({
        existing_ruleset_id                    = optional(number)
        template_repository                    = optional(object({ owner = string, repository = string }))
        license_template                       = optional(string)
        description                            = optional(string)
        homepage_url                           = optional(string)
        topics                                 = optional(list(string))
        visibility                             = optional(string)
        is_template                            = optional(bool)
        has_issues                             = optional(bool)
        has_projects                           = optional(bool)
        has_wiki                               = optional(bool)
        has_discussions                        = optional(bool)
        required_status_checks                 = optional(list(string))
        required_status_checks_integration_id  = optional(number)
        enable_secret_scanning                 = optional(bool)
        enable_private_vulnerability_reporting = optional(bool)
        enable_codeql_default_setup            = optional(bool)
        codeql_languages                       = optional(list(string))
        allow_auto_merge                       = optional(bool)
        allow_update_branch                    = optional(bool)
        web_commit_signoff_required            = optional(bool)
        archive_on_destroy                     = optional(bool)
        required_approving_review_count        = optional(number)
        dismiss_stale_reviews_on_push          = optional(bool)
        require_last_push_approval             = optional(bool)
        required_review_thread_resolution      = optional(bool)
        require_code_owner_review              = optional(bool)
        strict_required_status_checks          = optional(bool)
        require_signed_commits                 = optional(bool)
        require_linear_history                 = optional(bool)
        require_code_scanning_results          = optional(bool)
        protect_release_tags                   = optional(bool)
        release_tag_patterns                   = optional(list(string))
        secret_scanning_non_provider_patterns  = optional(bool)
        restrict_actions_to_verified           = optional(bool)
        allowed_actions_patterns               = optional(list(string))
        fork_pr_approval_policy                = optional(string)
        enable_immutable_releases              = optional(bool)
        require_actions_lockfile               = optional(bool)
      })
    )
  }

  # convert() drops these without an error. Rejected in main.tf.
  unknown_repository_settings = {
    for name, settings in var.repositories :
    name => setsubtract(keys(merge(var.repository_defaults, settings)), keys(local.repositories[name]))
  }
}
