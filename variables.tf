###############################################################################
# Target repository
###############################################################################

variable "owner" {
  description = "GitHub user or organization that owns the target repository."
  type        = string
}

variable "repository_name" {
  description = "Name of the repository to configure."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]+$", var.repository_name))
    error_message = "Repository name may only contain letters, digits, '.', '_' and '-'."
  }

  # One workspace (and so one state) per repository. Checked here, before any
  # refresh or import, so one repo's tfvars never plan against another's state.
  validation {
    condition     = terraform.workspace == var.repository_name
    error_message = "Workspace \"${terraform.workspace}\" does not match repository_name \"${var.repository_name}\". Run: terraform workspace select ${var.repository_name}"
  }
}

variable "create_repository" {
  description = "true: Terraform creates the repository. false: an existing repository is adopted via an import block."
  type        = bool
  default     = false
}

variable "template_repository" {
  description = "Template to create the repository from (only used when create_repository = true). Using Nullmage/python-base brings the CI workflow that provides the required 'check' status."
  type = object({
    owner      = string
    repository = string
  })
  default = null
}

variable "license_template" {
  description = "License template for new repositories not created from a template (only used when create_repository = true). Set null for none."
  type        = string
  default     = "mit"
}

variable "existing_ruleset_id" {
  description = "ID of an existing branch ruleset to adopt instead of creating a new one (avoids duplicate rulesets when adopting a repo). Find it with: gh api repos/OWNER/REPO/rulesets"
  type        = number
  default     = null
}

###############################################################################
# General settings (defaults mirror Nullmage/python-base)
###############################################################################

variable "description" {
  description = "Repository description."
  type        = string
  default     = null
}

variable "homepage_url" {
  description = "Repository homepage URL."
  type        = string
  default     = null
}

variable "topics" {
  description = "Repository topics."
  type        = list(string)
  default     = []
}

variable "visibility" {
  description = "Repository visibility: public, private or internal. Secret scanning on non-public repos requires GitHub Advanced Security."
  type        = string
  default     = "public"

  validation {
    condition     = contains(["public", "private", "internal"], var.visibility)
    error_message = "visibility must be one of: public, private, internal."
  }
}

variable "is_template" {
  description = "Mark the repository as a template repository."
  type        = bool
  default     = true
}

variable "has_issues" {
  description = "Enable GitHub Issues."
  type        = bool
  default     = true
}

variable "has_projects" {
  description = "Enable GitHub Projects."
  type        = bool
  default     = true
}

variable "has_wiki" {
  description = "Enable the wiki."
  type        = bool
  default     = false
}

variable "has_discussions" {
  description = "Enable GitHub Discussions."
  type        = bool
  default     = false
}

###############################################################################
# Branch ruleset
###############################################################################

variable "required_status_checks" {
  description = "Status check contexts that must pass before merging to the default branch. 'check' is the CI job in python-base. Empty list disables the rule."
  type        = list(string)
  default     = ["check"]
}

###############################################################################
# Security
###############################################################################

variable "enable_secret_scanning" {
  description = "Enable secret scanning and push protection."
  type        = bool
  default     = true
}

variable "enable_private_vulnerability_reporting" {
  description = "Allow users to privately report vulnerabilities (applied with the gh CLI)."
  type        = bool
  default     = true
}

variable "enable_codeql_default_setup" {
  description = "Enable CodeQL default setup (applied with the gh CLI). The repository must contain code in the selected languages."
  type        = bool
  default     = true
}

variable "codeql_languages" {
  description = "Languages analysed by CodeQL default setup."
  type        = list(string)
  default     = ["actions", "python"]
}

###############################################################################
# Opt-in best practices. Defaults reproduce python-base exactly; see README.
###############################################################################

variable "allow_auto_merge" {
  description = "Best practice: allow auto-merge so PRs merge as soon as checks pass."
  type        = bool
  default     = false
}

variable "allow_update_branch" {
  description = "Best practice: always suggest updating PR branches that are behind the base."
  type        = bool
  default     = false
}

variable "web_commit_signoff_required" {
  description = "Best practice (DCO projects): require sign-off on web-based commits."
  type        = bool
  default     = false
}

variable "archive_on_destroy" {
  description = "Archive instead of delete the repository on terraform destroy. Terraform-only safety net; does not change any repository setting."
  type        = bool
  default     = true
}

variable "required_approving_review_count" {
  description = "Best practice (2+ maintainers): number of approving reviews required."
  type        = number
  default     = 0

  validation {
    condition     = var.required_approving_review_count >= 0 && var.required_approving_review_count <= 10
    error_message = "required_approving_review_count must be between 0 and 10."
  }
}

variable "dismiss_stale_reviews_on_push" {
  description = "Best practice: dismiss approvals when new commits are pushed."
  type        = bool
  default     = false
}

variable "require_last_push_approval" {
  description = "Best practice: the most recent push must be approved by someone other than the pusher."
  type        = bool
  default     = false
}

variable "required_review_thread_resolution" {
  description = "Best practice: all review conversations must be resolved before merging."
  type        = bool
  default     = false
}

variable "require_code_owner_review" {
  description = "Best practice: require review from CODEOWNERS (needs a CODEOWNERS file)."
  type        = bool
  default     = false
}

variable "strict_required_status_checks" {
  description = "Best practice: branches must be up to date with the base before merging."
  type        = bool
  default     = false
}

variable "require_signed_commits" {
  description = "Best practice: commits on the default branch must have verified signatures."
  type        = bool
  default     = false
}

variable "require_linear_history" {
  description = "Best practice: explicitly forbid merge commits on the default branch."
  type        = bool
  default     = false
}

variable "require_code_scanning_results" {
  description = "Best practice: block merges when CodeQL finds errors or high/critical security alerts."
  type        = bool
  default     = false
}

variable "protect_release_tags" {
  description = "Best practice: add a tag ruleset preventing deletion or moving of release tags."
  type        = bool
  default     = false
}

variable "release_tag_patterns" {
  description = "Tag patterns protected when protect_release_tags = true."
  type        = list(string)
  default     = ["refs/tags/v*"]
}

variable "secret_scanning_non_provider_patterns" {
  description = "Best practice: also detect generic secrets (private keys, connection strings, ...)."
  type        = bool
  default     = false
}

variable "restrict_actions_to_verified" {
  description = "Best practice: only allow GitHub-owned actions, verified Marketplace creators and allowed_actions_patterns."
  type        = bool
  default     = false
}

variable "allowed_actions_patterns" {
  description = "Extra action patterns allowed when restrict_actions_to_verified = true, e.g. [\"astral-sh/setup-uv@*\"]."
  type        = list(string)
  default     = []
}
