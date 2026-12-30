# The hardened defaults are in defaults.organization.auto.tfvars. Settings without a default
# here must be passed, so that none is left out of that file by accident. A default of null means
# unset, which has a meaning of its own.

###############################################################################
# Target organization
###############################################################################

variable "existing" {
  description = "The organization's current settings, as returned by GitHub's REST API. The caller must also import the settings."
  type = object({
    id                                 = number
    login                              = string
    billing_email                      = string
    name                               = optional(string)
    description                        = optional(string)
    company                            = optional(string)
    blog                               = optional(string)
    email                              = optional(string)
    location                           = optional(string)
    twitter_username                   = optional(string)
    two_factor_requirement_enabled     = optional(bool)
    members_can_delete_repositories    = optional(bool)
    members_can_change_repo_visibility = optional(bool)
    plan                               = optional(object({ name = string }))

    deploy_keys_enabled_for_repositories = optional(bool)
  })
}

variable "existing_members" {
  description = "Current role (admin or member) by lower-case login. Only the owners if var.members is null."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "existing_teams" {
  description = "Current settings of the teams in var.teams that already exist, by name. The caller must also import them."
  type = map(object({
    description = optional(string)
    privacy     = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "repository_names" {
  description = "Names of the repositories managed by the caller, so that they are created before a team gets access to them."
  type        = map(string)
  default     = {}
  nullable    = false
}

###############################################################################
# Profile
###############################################################################

variable "billing_email" {
  description = "Billing email address. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.billing_email != ""
    error_message = "${var.existing.login}: billing_email can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "name" {
  description = "Display name. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.name != ""
    error_message = "${var.existing.login}: name can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "description" {
  description = "Description of the organization. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.description != ""
    error_message = "${var.existing.login}: description can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "company" {
  description = "Company name. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.company != ""
    error_message = "${var.existing.login}: company can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "blog" {
  description = "Website URL. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.blog != ""
    error_message = "${var.existing.login}: blog can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "email" {
  description = "Public email address. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.email != ""
    error_message = "${var.existing.login}: email can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "location" {
  description = "Location. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.location != ""
    error_message = "${var.existing.login}: location can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

variable "twitter_username" {
  description = "X (Twitter) username. Unset keeps the current one. It can't be cleared here, only on GitHub."
  type        = string
  default     = null

  validation {
    condition     = var.twitter_username != ""
    error_message = "${var.existing.login}: twitter_username can't be empty, because the provider can't clear it. Remove the setting and clear it on GitHub."
  }
}

###############################################################################
# Member privileges
###############################################################################

variable "default_repository_permission" {
  description = "What members can do in every repository without being given access: none, read, write or admin. Required, because lowering it can remove members' access to private repositories and delete their private forks."
  type        = string

  validation {
    condition     = contains(["none", "read", "write", "admin"], coalesce(var.default_repository_permission, "unset"))
    error_message = "${var.existing.login}: default_repository_permission must be set to one of: none, read, write, admin."
  }
}

variable "members_can_create_public_repositories" {
  description = "Members can create public repositories."
  type        = bool
  nullable    = false
}

variable "members_can_create_private_repositories" {
  description = "Members can create private repositories. Without public repositories, this needs GitHub Enterprise Cloud."
  type        = bool
  nullable    = false
}

variable "members_can_create_internal_repositories" {
  description = "Members can create internal repositories (GitHub Enterprise only)."
  type        = bool
  nullable    = false
}

variable "members_can_create_public_pages" {
  description = "Members can publish public GitHub Pages sites."
  type        = bool
  nullable    = false
}

variable "members_can_create_private_pages" {
  description = "Members can publish private GitHub Pages sites."
  type        = bool
  nullable    = false
}

variable "members_can_fork_private_repositories" {
  description = "Members can fork private repositories."
  type        = bool
  nullable    = false
}

variable "deploy_keys_enabled" {
  description = "Repositories can have deploy keys (applied with the gh CLI). Turning this off also disables the existing deploy keys of every repository."
  type        = bool
  nullable    = false
}

variable "has_organization_projects" {
  description = "Enable projects for the organization."
  type        = bool
  nullable    = false
}

variable "has_repository_projects" {
  description = "Allow projects in the organization's repositories."
  type        = bool
  nullable    = false
}

variable "web_commit_signoff_required" {
  description = "Require sign-off on web-based commits in every repository (DCO projects)."
  type        = bool
  nullable    = false
}

###############################################################################
# Actions
###############################################################################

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
  description = "Repositories may let their workflows create and approve pull requests with GITHUB_TOKEN. If this is false, no repository can."
  type        = bool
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
    error_message = "${var.existing.login}: fork_pr_approval_policy must be one of: first_time_contributors_new_to_github, first_time_contributors, all_external_contributors."
  }
}

###############################################################################
# Security
###############################################################################

variable "enable_private_secret_scanning" {
  description = "New private and internal repositories start with secret scanning and push protection. Turns on GitHub Advanced Security for them, which uses paid licences."
  type        = bool
  nullable    = false
}

###############################################################################
# Rulesets for every repository. They need GitHub Team or Enterprise and also cover
# repositories that aren't managed here.
###############################################################################

variable "protect_default_branches" {
  description = "Add a ruleset that blocks deleting and force-pushing default branches and requires a pull request."
  type        = bool
  nullable    = false
}

variable "protect_default_branches_except" {
  description = "Repositories that the default-branch ruleset doesn't cover, by name or pattern, such as legacy-*. Their release tags stay protected."
  type        = list(string)
  nullable    = false
}

variable "required_approving_review_count" {
  description = "Number of approving reviews the default-branch ruleset requires (needs 2+ maintainers in every repository it covers)."
  type        = number
  nullable    = false

  validation {
    condition     = var.required_approving_review_count >= 0 && var.required_approving_review_count <= 10
    error_message = "${var.existing.login}: required_approving_review_count must be between 0 and 10."
  }
}

variable "dismiss_stale_reviews_on_push" {
  description = "The default-branch ruleset dismisses approvals when new commits are pushed."
  type        = bool
  nullable    = false
}

variable "required_review_thread_resolution" {
  description = "The default-branch ruleset requires all review conversations to be resolved before merging."
  type        = bool
  nullable    = false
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

###############################################################################
# Warnings
###############################################################################

variable "warn" {
  description = "Which warnings to show. They change nothing on GitHub: false only hides the warning, for a risk that is accepted. two_factor_required: the organization doesn't require two-factor authentication. members_can_delete_repositories and members_can_change_repo_visibility: members with admin access to a repository can delete or transfer it, or make it public. single_owner: the organization has only one owner."
  type = object({
    two_factor_required                = bool
    members_can_delete_repositories    = bool
    members_can_change_repo_visibility = bool
    single_owner                       = bool
  })
  nullable = false

  validation {
    condition     = alltrue([for show in values(var.warn) : show != null])
    error_message = "${var.existing.login}: every setting in warn must be true or false."
  }
}

###############################################################################
# Members and teams
###############################################################################

variable "members" {
  description = "Role (admin or member) by lower-case login. Someone who is new is invited, and someone who is no longer listed is removed from the organization. Members who were never listed are left alone. null manages no members."
  type        = map(string)
  default     = null

  validation {
    condition     = alltrue([for role in values(coalesce(var.members, {})) : contains(["admin", "member"], coalesce(role, "unset"))])
    error_message = "${var.existing.login}: the role of every member must be admin or member."
  }

  validation {
    condition     = var.members == null || contains(values(coalesce(var.members, {})), "admin")
    error_message = "${var.existing.login}: members must list at least one admin."
  }
}

variable "teams" {
  description = "Teams by name, with lower-case logins. Unset description and privacy keep the current ones; a new team is visible to all members (closed). If anyone is listed in members or maintainers, everyone else is removed from the team. repositories maps a repository to pull, triage, push, maintain, admin or a custom role."
  type = map(object({
    description  = optional(string)
    privacy      = optional(string)
    members      = optional(set(string), [])
    maintainers  = optional(set(string), [])
    repositories = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for team in values(var.teams) : contains(["closed", "secret"], coalesce(team.privacy, "closed"))])
    error_message = "${var.existing.login}: the privacy of a team must be closed or secret."
  }
}
