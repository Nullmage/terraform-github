# The hardened defaults are in defaults.environment.auto.tfvars. Settings without a default
# here must be passed, so that none is left out of that file by accident.

###############################################################################
# Target environment
###############################################################################

variable "repository" {
  description = "Name of the repository that the environment belongs to."
  type        = string
  nullable    = false
}

variable "default_branch" {
  description = "Default branch of the repository. Replaces ~DEFAULT_BRANCH in deployment_branch_patterns."
  type        = string
}

variable "name" {
  description = "Name of the environment, which workflows refer to."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 255
    error_message = "The name of an environment must have 1 to 255 characters."
  }
}

variable "existing_deployment_policies" {
  description = "The branch and tag patterns that the environment has on GitHub, such as branch:main and tag:v*. A pattern that is also listed must be imported by the caller."
  type        = set(string)
  default     = []
  nullable    = false
}

###############################################################################
# Which branches and tags may deploy
###############################################################################

variable "restrict_deployment_refs" {
  description = "Only let the branches and tags in deployment_branch_patterns and deployment_tag_patterns deploy. Off lets every branch and tag deploy."
  type        = bool
  nullable    = false
}

variable "deployment_branch_patterns" {
  description = "Branches that may deploy when restrict_deployment_refs = true, for example release/*. ~DEFAULT_BRANCH is the default branch. A * doesn't match a /."
  type        = set(string)
  nullable    = false

  validation {
    condition     = !var.restrict_deployment_refs || length(var.deployment_branch_patterns) + length(var.deployment_tag_patterns) > 0
    error_message = "${var.name}: nothing could deploy, because restrict_deployment_refs is on and there are no patterns. Set deployment_branch_patterns or deployment_tag_patterns."
  }
}

variable "deployment_tag_patterns" {
  description = "Tags that may deploy when restrict_deployment_refs = true, for example v*."
  type        = set(string)
  nullable    = false

  # Unlike in rulesets, GitHub would take the prefix as part of the name.
  validation {
    condition     = alltrue([for pattern in var.deployment_tag_patterns : !startswith(pattern, "refs/")])
    error_message = "${var.name}: deployment_tag_patterns must not start with refs/tags/. Use for example v*."
  }
}

###############################################################################
# Protection
###############################################################################

# Lists, because the length of a set isn't known while the ID of a new team isn't.
variable "reviewer_user_ids" {
  description = "IDs of the users who can approve a deployment. They need read access to the repository."
  type        = list(number)
  nullable    = false

  validation {
    condition     = length(var.reviewer_user_ids) + length(var.reviewer_team_ids) <= 6
    error_message = "${var.name}: an environment can have at most 6 reviewers, users and teams together."
  }
}

variable "reviewer_team_ids" {
  description = "IDs of the teams whose members can approve a deployment. They need read access to the repository."
  type        = list(number)
  nullable    = false
}

variable "prevent_self_review" {
  description = "Don't let someone approve a deployment that they started. Does nothing without reviewers."
  type        = bool
  nullable    = false
}

variable "can_admins_bypass" {
  description = "Let repository admins deploy without waiting for the protection rules."
  type        = bool
  nullable    = false
}

variable "wait_timer" {
  description = "Minutes to wait before a deployment starts, at most 43200 (30 days)."
  type        = number
  nullable    = false

  validation {
    condition     = var.wait_timer >= 0 && var.wait_timer <= 43200 && floor(var.wait_timer) == var.wait_timer
    error_message = "${var.name}: wait_timer must be a whole number of minutes from 0 to 43200 (30 days)."
  }
}

###############################################################################
# Variables
###############################################################################

variable "variables" {
  description = "Actions variables of the environment, by upper-case name. Not for secrets: anyone who can read the repository's settings or the state can read them."
  type        = map(string)
  nullable    = false
}
