# A variable with a default is not nullable, so passing null means "use the default".
# The exceptions are variables where null has a meaning of its own.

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
  description = "Template to create the repository from (only used when the repository doesn't exist yet). Using Nullmage/python-base brings the CI workflow that provides the required 'check' status."
  type = object({
    owner      = string
    repository = string
  })
  default = null
}

variable "license_template" {
  description = "License template for new repositories not created from a template (only used when the repository doesn't exist yet). Set null for none."
  type        = string
  default     = "mit"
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
  default     = false
  nullable    = false
}

variable "has_issues" {
  description = "Enable GitHub Issues."
  type        = bool
  default     = true
  nullable    = false
}

variable "has_projects" {
  description = "Enable GitHub Projects."
  type        = bool
  default     = true
  nullable    = false
}

variable "has_wiki" {
  description = "Enable the wiki."
  type        = bool
  default     = false
  nullable    = false
}

variable "has_discussions" {
  description = "Enable GitHub Discussions."
  type        = bool
  default     = false
  nullable    = false
}

###############################################################################
# Branch ruleset
###############################################################################

variable "required_status_checks" {
  description = "Status check contexts that must pass before merging to the default branch. 'check' is the CI job in python-base. Empty list disables the rule."
  type        = list(string)
  default     = ["check"]
  nullable    = false
}

variable "required_status_checks_integration_id" {
  description = "ID of the GitHub App that must report the required status checks, so no other app can fake them. 15368 is GitHub Actions. Set null to accept any app."
  type        = number
  default     = 15368
}

###############################################################################
# Security
###############################################################################

variable "enable_secret_scanning" {
  description = "Enable secret scanning and push protection."
  type        = bool
  default     = true
  nullable    = false
}

variable "enable_private_vulnerability_reporting" {
  description = "Allow users to privately report vulnerabilities (applied with the gh CLI)."
  type        = bool
  default     = true
  nullable    = false
}

variable "enable_codeql_default_setup" {
  description = "Enable CodeQL default setup (applied with the gh CLI). The repository must contain code in the selected languages."
  type        = bool
  default     = true
  nullable    = false
}

variable "codeql_languages" {
  description = "Languages analysed by CodeQL default setup."
  type        = list(string)
  default     = ["actions", "python"]
  nullable    = false
}

###############################################################################
# Best practices. On by default, except those that need 2+ maintainers, DCO, a
# file in the target repository or a GitHub plan that offers them; see README.
###############################################################################

variable "allow_auto_merge" {
  description = "Allow auto-merge so PRs merge as soon as checks pass."
  type        = bool
  default     = true
  nullable    = false
}

variable "allow_update_branch" {
  description = "Always suggest updating PR branches that are behind the base."
  type        = bool
  default     = true
  nullable    = false
}

variable "web_commit_signoff_required" {
  description = "Require sign-off on web-based commits (DCO projects)."
  type        = bool
  default     = false
  nullable    = false
}

variable "archive_on_destroy" {
  description = "Archive instead of delete the repository on terraform destroy. Terraform-only safety net; does not change any repository setting."
  type        = bool
  default     = true
  nullable    = false
}

variable "required_approving_review_count" {
  description = "Number of approving reviews required (needs 2+ maintainers)."
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.required_approving_review_count >= 0 && var.required_approving_review_count <= 10
    error_message = "${var.name}: required_approving_review_count must be between 0 and 10."
  }
}

variable "dismiss_stale_reviews_on_push" {
  description = "Dismiss approvals when new commits are pushed."
  type        = bool
  default     = true
  nullable    = false
}

variable "require_last_push_approval" {
  description = "The most recent push must be approved by someone other than the pusher."
  type        = bool
  default     = false
  nullable    = false
}

variable "required_review_thread_resolution" {
  description = "All review conversations must be resolved before merging."
  type        = bool
  default     = true
  nullable    = false
}

variable "require_code_owner_review" {
  description = "Require review from CODEOWNERS (needs a CODEOWNERS file)."
  type        = bool
  default     = false
  nullable    = false
}

variable "strict_required_status_checks" {
  description = "Branches must be up to date with the base before merging."
  type        = bool
  default     = true
  nullable    = false
}

variable "require_signed_commits" {
  description = "Commits on the default branch must have verified signatures."
  type        = bool
  default     = true
  nullable    = false
}

variable "require_linear_history" {
  description = "Explicitly forbid merge commits on the default branch."
  type        = bool
  default     = true
  nullable    = false
}

variable "require_code_scanning_results" {
  description = "Block merges when CodeQL finds errors or high/critical security alerts."
  type        = bool
  default     = true
  nullable    = false
}

variable "protect_release_tags" {
  description = "Add a tag ruleset preventing deletion or moving of release tags."
  type        = bool
  default     = true
  nullable    = false
}

variable "release_tag_patterns" {
  description = "Tag patterns protected when protect_release_tags = true."
  type        = list(string)
  default     = ["refs/tags/v*"]
  nullable    = false
}

variable "secret_scanning_non_provider_patterns" {
  description = "Also detect generic secrets (private keys, connection strings, ...). null leaves it unmanaged. GitHub silently ignores this on repositories where it is not available, such as python-base (public, personal account)."
  type        = bool
  default     = null
}

variable "restrict_actions_to_verified" {
  description = "Only allow GitHub-owned actions, verified Marketplace creators and allowed_actions_patterns."
  type        = bool
  default     = true
  nullable    = false
}

variable "allowed_actions_patterns" {
  description = "Extra action patterns allowed when restrict_actions_to_verified = true. The default is the action python-base's CI uses."
  type        = list(string)
  default     = ["astral-sh/setup-uv@*"]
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
  default     = "all_external_contributors"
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
  default     = true
  nullable    = false
}

variable "require_actions_lockfile" {
  description = "Block workflows that are not covered by .github/workflows/actions.lock (applied with the gh CLI). Commit the lockfile first, see README. Setting this back to false does NOT remove the policy, see Known gaps in the README."
  type        = bool
  default     = false
  nullable    = false
}
