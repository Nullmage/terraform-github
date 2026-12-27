# The hardened defaults for repositories: what every repository gets unless its own
# settings say otherwise. Terraform loads this file by itself.
#
# Don't edit it for one owner. Override a setting in owners/<owner>.tfvars instead, in
# repository_overrides or a repository (see README).
#
# Every setting is described in modules/repository/variables.tf. The commented ones have
# no default.
#
# repository_defaults lists every setting. The other blocks are exceptions, for what
# GitHub doesn't offer for private repositories or on GitHub Free.

repository_defaults = {
  # visibility: must be set for each repository, so that adopting one never changes
  # it by accident.

  # --- Descriptive settings: unset keeps what GitHub has -------------------------
  # description, homepage_url, topics

  # --- Creating a repository -----------------------------------------------------
  # template_repository: unset creates the repository without a template.
  license_template = "mit" # only without a template; null for none

  # --- Features ------------------------------------------------------------------
  is_template     = false
  has_issues      = true
  has_projects    = true
  has_wiki        = false
  has_discussions = false

  # --- Pull requests -------------------------------------------------------------
  # The ruleset for the default branch allows the same merge methods.
  allow_squash_merge          = true
  allow_merge_commit          = false # true needs require_linear_history = false
  allow_rebase_merge          = false
  squash_merge_commit_title   = "PR_TITLE" # or COMMIT_OR_PR_TITLE
  squash_merge_commit_message = "PR_BODY"  # or COMMIT_MESSAGES, BLANK
  delete_branch_on_merge      = true
  allow_auto_merge            = true # merges as soon as the required checks pass
  allow_update_branch         = true # suggests updating a branch that is behind

  # --- Default branch: no deletion or force push, and changes by PR only ---------
  # existing_ruleset_id: set it for a repository that already has a branch ruleset.
  protect_default_branch            = true  # without it, the settings below do nothing
  required_approving_review_count   = 0     # 1 with 2+ maintainers; you can't approve your own PR
  dismiss_stale_reviews_on_push     = true  # an approval covers the code that is merged
  required_review_thread_resolution = true  # no open feedback is merged by accident
  require_last_push_approval        = false # true with 2+ maintainers
  require_code_owner_review         = false # true with 2+ maintainers and a CODEOWNERS file
  require_signed_commits            = true  # verified authorship
  require_linear_history            = true  # no merge commits
  web_commit_signoff_required       = false # true for projects that use the DCO

  # --- Status checks -------------------------------------------------------------
  required_status_checks                = []    # the CI jobs that must pass; differs per repository
  strict_required_status_checks         = true  # they must run against the latest base branch
  required_status_checks_integration_id = 15368 # only GitHub Actions can report them; null for any app

  # --- Releases ------------------------------------------------------------------
  protect_release_tags      = true # no deleting or moving
  release_tag_patterns      = ["refs/tags/v*"]
  enable_immutable_releases = true # locks the tag and assets once published

  # --- Security ------------------------------------------------------------------
  # secret_scanning_non_provider_patterns: unset leaves it unmanaged, because GitHub
  # doesn't offer it everywhere.
  enable_secret_scanning                  = true # with push protection
  enable_private_vulnerability_reporting  = true
  enable_codeql_default_setup             = true
  codeql_languages                        = ["actions"]      # the workflows; add the languages of the code
  codeql_query_suite                      = "default"        # or extended: finds more, with more false positives
  require_code_scanning_results           = true             # no merging with serious CodeQL alerts
  code_scanning_alerts_threshold          = "errors"         # or none, errors_and_warnings, all
  code_scanning_security_alerts_threshold = "high_or_higher" # or none, critical, medium_or_higher, all

  # --- GitHub Actions: always SHA pinning and a read-only workflow token ---------
  restrict_actions_to_verified            = true # only actions by GitHub, verified creators and the list below
  allowed_actions_patterns                = []
  fork_pr_approval_policy                 = "all_external_contributors" # fork PRs need approval to run workflows
  allow_actions_to_create_and_approve_prs = false                       # true for tools such as release-please
  require_actions_lockfile                = false                       # true once the repository has a lockfile

  # --- Deployment environments: their defaults are in defaults.environment.auto.tfvars ---
  environments = {}

  # --- Terraform only ------------------------------------------------------------
  archive_on_destroy = true # never delete a repository
}

# Private and internal repositories, on every plan: these are paid add-ons, or for
# public repositories only.
private_repository_defaults = {
  enable_secret_scanning                 = false # needs GitHub Secret Protection
  enable_codeql_default_setup            = false # needs GitHub Code Security
  require_code_scanning_results          = false # needs GitHub Code Security
  enable_private_vulnerability_reporting = false # public repositories only
}

# Private repositories on GitHub Free, in addition. The plan fails if one of these is
# changed there.
free_private_repository_defaults = {
  protect_default_branch = false
  protect_release_tags   = false
  allow_auto_merge       = false
  environments           = {}
}
