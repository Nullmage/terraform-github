# Each managed repository is described by one YAML file, <repository>.yml, in
# var.repositories_path. Files starting with a dot, such as
# .pre-commit-config.yaml, are skipped.
locals {
  repository_files = {
    for file in fileset("${path.root}/${var.repositories_path}", "[^.]*.{yml,yaml}") :
    replace(file, "/\\.ya?ml$/", "") => yamldecode(file("${path.root}/${var.repositories_path}/${file}"))
  }

  # Every setting a file may contain. null means the default in
  # modules/repository/variables.tf. A new setting must also be passed to the
  # module in main.tf.
  repository_settings = {
    existing_ruleset_id                    = null
    template_repository                    = null
    description                            = null
    homepage_url                           = null
    topics                                 = null
    visibility                             = null
    is_template                            = null
    has_issues                             = null
    has_projects                           = null
    has_wiki                               = null
    has_discussions                        = null
    required_status_checks                 = null
    enable_secret_scanning                 = null
    enable_private_vulnerability_reporting = null
    enable_codeql_default_setup            = null
    codeql_languages                       = null
    allow_auto_merge                       = null
    allow_update_branch                    = null
    web_commit_signoff_required            = null
    archive_on_destroy                     = null
    required_approving_review_count        = null
    dismiss_stale_reviews_on_push          = null
    require_last_push_approval             = null
    required_review_thread_resolution      = null
    require_code_owner_review              = null
    strict_required_status_checks          = null
    require_signed_commits                 = null
    require_linear_history                 = null
    require_code_scanning_results          = null
    protect_release_tags                   = null
    release_tag_patterns                   = null
    secret_scanning_non_provider_patterns  = null
    restrict_actions_to_verified           = null
    allowed_actions_patterns               = null
    fork_pr_approval_policy                = null
    enable_immutable_releases              = null
    require_actions_lockfile               = null

    # null has a meaning of its own for these two, so the module's defaults are
    # repeated here.
    license_template                      = "mit"
    required_status_checks_integration_id = 15368
  }

  repositories = {
    for name, settings in local.repository_files :
    name => merge(local.repository_settings, settings)
  }

  # Misspelled settings would otherwise be ignored. See outputs.tf.
  unknown_repository_settings = flatten([
    for name, settings in local.repository_files : [
      for key in setsubtract(try(keys(settings), []), keys(local.repository_settings)) : "${name}: ${key}"
    ]
  ])
}
