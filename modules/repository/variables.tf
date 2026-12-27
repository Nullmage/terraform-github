# The hardened defaults are in defaults.repository.auto.tfvars. Settings without a default
# here must be passed, so that none is left out of that file by accident. A default of null means
# unset, which has a meaning of its own.

###############################################################################
# Target repository
###############################################################################

variable "name" {
  description = "Name of the repository to configure."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]+$", var.name))
    error_message = "${var.name}: a repository name may only contain letters, digits, '.', '_' and '-'."
  }
}

variable "existing" {
  description = "The repository's current settings on GitHub, or null if it doesn't exist yet and must be created. An existing repository must also be imported by the caller."
  type = object({
    description  = string
    homepage_url = string
    topics       = list(string)
    visibility   = string
  })
}

variable "template_repository" {
  description = "Template to create the repository from (only used when the repository doesn't exist yet)."
  type = object({
    owner      = string
    repository = string
  })
  default = null
}

variable "license_template" {
  description = "License template for new repositories not created from a template (only used when the repository doesn't exist yet). Set null for none."
  type        = string
}

###############################################################################
# General settings
###############################################################################

variable "description" {
  description = "Repository description. Unset keeps the current one; \"\" clears it."
  type        = string
  default     = null
}

variable "homepage_url" {
  description = "Repository homepage URL. Unset keeps the current one; \"\" clears it."
  type        = string
  default     = null
}

variable "topics" {
  description = "Repository topics. Unset keeps the current ones; [] clears them."
  type        = list(string)
  default     = null
}

variable "visibility" {
  description = "Repository visibility: public, private or internal. Required, so that adopting a repository never changes it by accident. Secret scanning on non-public repos requires GitHub Advanced Security."
  type        = string

  validation {
    condition     = contains(["public", "private", "internal"], coalesce(var.visibility, "unset"))
    error_message = "${var.name}: visibility must be set to one of: public, private, internal."
  }
}

variable "is_template" {
  description = "Mark the repository as a template repository."
  type        = bool
  nullable    = false
}

variable "has_issues" {
  description = "Enable GitHub Issues."
  type        = bool
  nullable    = false
}

variable "has_projects" {
  description = "Enable GitHub Projects."
  type        = bool
  nullable    = false
}

variable "has_wiki" {
  description = "Enable the wiki."
  type        = bool
  nullable    = false
}

variable "has_discussions" {
  description = "Enable GitHub Discussions."
  type        = bool
  nullable    = false
}

###############################################################################
# Branch ruleset
###############################################################################

variable "protect_default_branch" {
  description = "Add a ruleset that blocks deleting and force-pushing the default branch and requires a pull request. Without it, the settings for approvals, commits, status checks and code scanning results do nothing. Private repositories need GitHub Pro, Team or Enterprise."
  type        = bool
  nullable    = false
}

variable "required_status_checks" {
  description = "Status check contexts that must pass before merging to the default branch. For GitHub Actions, that is the name of the job. Empty list disables the rule."
  type        = list(string)
  nullable    = false
}

variable "required_status_checks_integration_id" {
  description = "ID of the GitHub App that must report the required status checks, so no other app can fake them. 15368 is GitHub Actions. Set null to accept any app."
  type        = number
}

###############################################################################
# Security
###############################################################################

variable "enable_secret_scanning" {
  description = "Enable secret scanning and push protection."
  type        = bool
  nullable    = false
}

variable "enable_private_vulnerability_reporting" {
  description = "Allow users to privately report vulnerabilities (applied with the gh CLI)."
  type        = bool
  nullable    = false
}

variable "enable_codeql_default_setup" {
  description = "Enable CodeQL default setup (applied with the gh CLI). The repository must contain code in the selected languages."
  type        = bool
  nullable    = false
}

variable "codeql_languages" {
  description = "Languages analysed by CodeQL default setup. GitHub rejects languages that the repository doesn't contain; actions means its workflows."
  type        = list(string)
  nullable    = false
}

variable "codeql_query_suite" {
  description = "Queries that CodeQL default setup runs: default or extended, which finds more but with more false positives."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["default", "extended"], var.codeql_query_suite)
    error_message = "${var.name}: codeql_query_suite must be one of: default, extended."
  }
}

###############################################################################
# Best practices, see README. Some need 2+ maintainers, DCO, a file in the target
# repository or a GitHub plan that offers them.
###############################################################################

variable "allow_squash_merge" {
  description = "Allow squash merging pull requests, also in the default branch ruleset. At least one merge method must be allowed."
  type        = bool
  nullable    = false

  validation {
    condition     = var.allow_squash_merge || var.allow_merge_commit || var.allow_rebase_merge
    error_message = "${var.name}: at least one of allow_squash_merge, allow_merge_commit and allow_rebase_merge must be true."
  }
}

variable "allow_merge_commit" {
  description = "Allow merging pull requests with a merge commit, also in the default branch ruleset. Needs require_linear_history = false if protect_default_branch is on."
  type        = bool
  nullable    = false

  validation {
    condition     = !(var.allow_merge_commit && var.protect_default_branch && var.require_linear_history)
    error_message = "${var.name}: allow_merge_commit has no effect on the default branch while require_linear_history forbids merge commits. Set require_linear_history = false."
  }
}

variable "allow_rebase_merge" {
  description = "Allow rebase merging pull requests, also in the default branch ruleset."
  type        = bool
  nullable    = false
}

variable "squash_merge_commit_title" {
  description = "Default title of a squash merge commit: PR_TITLE or COMMIT_OR_PR_TITLE (the commit's title if the pull request has only one). Only applied when allow_squash_merge = true."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["PR_TITLE", "COMMIT_OR_PR_TITLE"], var.squash_merge_commit_title)
    error_message = "${var.name}: squash_merge_commit_title must be one of: PR_TITLE, COMMIT_OR_PR_TITLE."
  }
}

variable "squash_merge_commit_message" {
  description = "Default message of a squash merge commit: PR_BODY, COMMIT_MESSAGES or BLANK. Only applied when allow_squash_merge = true."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["PR_BODY", "COMMIT_MESSAGES", "BLANK"], var.squash_merge_commit_message)
    error_message = "${var.name}: squash_merge_commit_message must be one of: PR_BODY, COMMIT_MESSAGES, BLANK."
  }
}

variable "delete_branch_on_merge" {
  description = "Delete the head branch of a pull request once it is merged."
  type        = bool
  nullable    = false
}

variable "allow_auto_merge" {
  description = "Allow auto-merge so PRs merge as soon as checks pass."
  type        = bool
  nullable    = false
}

variable "allow_update_branch" {
  description = "Always suggest updating PR branches that are behind the base."
  type        = bool
  nullable    = false
}

variable "web_commit_signoff_required" {
  description = "Require sign-off on web-based commits (DCO projects)."
  type        = bool
  nullable    = false
}

variable "archive_on_destroy" {
  description = "Archive instead of delete the repository on terraform destroy. Terraform-only safety net; does not change any repository setting."
  type        = bool
  nullable    = false
}

variable "required_approving_review_count" {
  description = "Number of approving reviews required (needs 2+ maintainers)."
  type        = number
  nullable    = false

  validation {
    condition     = var.required_approving_review_count >= 0 && var.required_approving_review_count <= 10
    error_message = "${var.name}: required_approving_review_count must be between 0 and 10."
  }
}

variable "dismiss_stale_reviews_on_push" {
  description = "Dismiss approvals when new commits are pushed."
  type        = bool
  nullable    = false
}

variable "require_last_push_approval" {
  description = "The most recent push must be approved by someone other than the pusher."
  type        = bool
  nullable    = false
}

variable "required_review_thread_resolution" {
  description = "All review conversations must be resolved before merging."
  type        = bool
  nullable    = false
}

variable "require_code_owner_review" {
  description = "Require review from CODEOWNERS (needs a CODEOWNERS file)."
  type        = bool
  nullable    = false
}

variable "strict_required_status_checks" {
  description = "Branches must be up to date with the base before merging."
  type        = bool
  nullable    = false
}

variable "require_signed_commits" {
  description = "Commits on the default branch must have verified signatures."
  type        = bool
  nullable    = false
}

variable "require_linear_history" {
  description = "Explicitly forbid merge commits on the default branch."
  type        = bool
  nullable    = false
}

variable "require_code_scanning_results" {
  description = "Block merges until CodeQL has run, and when it finds alerts at or above code_scanning_alerts_threshold or code_scanning_security_alerts_threshold."
  type        = bool
  nullable    = false
}

variable "code_scanning_alerts_threshold" {
  description = "Which CodeQL alerts block a merge when require_code_scanning_results = true, apart from security alerts: none, errors, errors_and_warnings or all."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["none", "errors", "errors_and_warnings", "all"], var.code_scanning_alerts_threshold)
    error_message = "${var.name}: code_scanning_alerts_threshold must be one of: none, errors, errors_and_warnings, all."
  }
}

variable "code_scanning_security_alerts_threshold" {
  description = "Which CodeQL security alerts block a merge when require_code_scanning_results = true: none, critical, high_or_higher, medium_or_higher or all."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["none", "critical", "high_or_higher", "medium_or_higher", "all"], var.code_scanning_security_alerts_threshold)
    error_message = "${var.name}: code_scanning_security_alerts_threshold must be one of: none, critical, high_or_higher, medium_or_higher, all."
  }
}

variable "protect_release_tags" {
  description = "Add a tag ruleset preventing deletion or moving of release tags."
  type        = bool
  nullable    = false
}

variable "release_tag_patterns" {
  description = "Tag patterns protected when protect_release_tags = true."
  type        = list(string)
  nullable    = false
}

variable "secret_scanning_non_provider_patterns" {
  description = "Also detect generic secrets (private keys, connection strings, ...). null leaves it unmanaged. GitHub silently ignores this on repositories where it is not available, such as public repositories of a personal account."
  type        = bool
  default     = null
}

variable "restrict_actions_to_verified" {
  description = "Only allow GitHub-owned actions, verified Marketplace creators and allowed_actions_patterns."
  type        = bool
  nullable    = false
}

variable "allowed_actions_patterns" {
  description = "Extra action patterns allowed when restrict_actions_to_verified = true."
  type        = list(string)
  nullable    = false
}

variable "allow_actions_to_create_and_approve_prs" {
  description = "Workflows can create and approve pull requests with GITHUB_TOKEN, if they also ask for the pull-requests: write permission. Their approvals count towards required_approving_review_count. In an organization, the organization must allow it too."
  type        = bool
  nullable    = false
}

variable "organization_restricts_actions" {
  description = "The organization restricts which actions may run. Its policy then applies, and restrict_actions_to_verified and allowed_actions_patterns are ignored."
  type        = bool
  default     = false
  nullable    = false
}

variable "fork_pr_approval_policy" {
  description = "Whose fork pull requests need approval before workflows run (public repositories only, applied with the gh CLI)."
  type        = string
  nullable    = false

  validation {
    condition = contains([
      "first_time_contributors_new_to_github",
      "first_time_contributors",
      "all_external_contributors",
    ], var.fork_pr_approval_policy)
    error_message = "${var.name}: fork_pr_approval_policy must be one of: first_time_contributors_new_to_github, first_time_contributors, all_external_contributors."
  }
}

variable "enable_immutable_releases" {
  description = "Lock the tag and assets of every new release once it is published (applied with the gh CLI)."
  type        = bool
  nullable    = false
}

variable "require_actions_lockfile" {
  description = "Block workflows that are not covered by .github/workflows/actions.lock (applied with the gh CLI). Commit the lockfile first, see README. Setting this back to false does NOT remove the policy, see Known gaps in the README."
  type        = bool
  nullable    = false
}
