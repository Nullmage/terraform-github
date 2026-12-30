# The hardened defaults for organizations: what an organization gets unless its own
# settings say otherwise. Terraform loads this file by itself.
#
# Don't edit it for one owner. Override a setting in owners/<owner>.tfvars instead, in
# organization (see docs/organizations.md).
#
# Every setting is described in modules/organization/variables.tf. The commented ones
# have no default.
#
# organization_defaults lists every setting. The other block is exceptions, for what
# GitHub doesn't offer on GitHub Free.

organization_defaults = {
  # default_repository_permission: must be set for each organization, because lowering
  # it can remove members' access.

  # --- Descriptive settings: unset keeps what GitHub has -------------------------
  # billing_email, name, description, company, blog, email, location, twitter_username

  # --- Members and teams: unset manages nobody -----------------------------------
  # members, teams

  # --- Member privileges ---------------------------------------------------------
  members_can_create_public_repositories   = false
  members_can_create_private_repositories  = false # true without public ones needs GitHub Enterprise Cloud
  members_can_create_internal_repositories = false # GitHub Enterprise only
  members_can_create_public_pages          = false
  members_can_create_private_pages         = false
  members_can_fork_private_repositories    = false
  has_organization_projects                = true
  has_repository_projects                  = true
  web_commit_signoff_required              = false # true for projects that use the DCO
  deploy_keys_enabled                      = false # turning them off also disables the existing ones

  # --- GitHub Actions: always SHA pinning and a read-only workflow token ---------
  restrict_actions_to_verified            = true # only actions by GitHub, verified creators and the list below
  allowed_actions_patterns                = []
  fork_pr_approval_policy                 = "all_external_contributors" # fork PRs need approval to run workflows
  allow_actions_to_create_and_approve_prs = false                       # true lets each repository decide

  # --- Rulesets for every repository, also those not managed here ----------------
  # existing_ruleset_id: set it if there already is a default-branch ruleset.
  protect_default_branches = true # no deletion or force push, and changes by PR only
  protect_release_tags     = true # no deleting or moving
  release_tag_patterns     = ["refs/tags/v*"]

  # The ruleset for default branches. A repository can be stricter, but not less strict.
  protect_default_branches_except   = []   # repositories it doesn't cover, such as ["legacy-*"]
  required_approving_review_count   = 0    # 1 if every repository has 2+ maintainers
  dismiss_stale_reviews_on_push     = true # an approval covers the code that is merged
  required_review_thread_resolution = true # no open feedback is merged by accident

  # --- Security ------------------------------------------------------------------
  enable_private_secret_scanning = false # uses paid GitHub Advanced Security licences

  # --- Warnings ------------------------------------------------------------------
  # Which warnings to show. false accepts the risk and changes nothing on GitHub. An
  # organization's file only needs the ones that differ.
  warn = {
    two_factor_required                = true # the organization doesn't require two-factor authentication
    members_can_delete_repositories    = true # repository admins can delete or transfer it
    members_can_change_repo_visibility = true # repository admins can make it public
    single_owner                       = true # the organization has only one owner
  }
}

# Organizations on GitHub Free, which has no organization rulesets.
free_organization_defaults = {
  protect_default_branches = false
  protect_release_tags     = false
}
