variable "owner" {
  description = "GitHub user or organization that owns the managed resources. Must be the name of the selected workspace, so that one owner's settings are never applied to another owner's state."
  type        = string
  # Only so that a forgotten -var-file gives the error below instead of a prompt.
  default = null

  validation {
    condition = var.owner == local.workspace
    error_message = (var.owner == null
      ? "No owner is set. Pass the owner's file: terraform plan -var-file=\"owners/${replace(local.workspace, "/^default$/", "<owner>")}.tfvars\""
      : "The owner is ${var.owner}, but the selected workspace is ${local.workspace}. Select the workspace named after the owner (terraform workspace select ${var.owner}), or pass another -var-file."
    )
  }
}

variable "subscription" {
  description = "GitHub plan of the owner: free, pro (personal accounts only), team or enterprise. Decides which defaults apply."
  type        = string
  # Only so that leaving it out gives the error below instead of a prompt.
  default = null

  validation {
    condition     = contains(["free", "pro", "team", "enterprise"], coalesce(var.subscription, "unset"))
    error_message = "subscription must be set to the owner's GitHub plan: free, pro, team or enterprise. It is shown on GitHub under Settings > Billing and licensing."
  }

  validation {
    condition     = var.subscription != "pro" || var.organization == null
    error_message = "subscription is pro, but only personal accounts can have GitHub Pro. An organization has free, team or enterprise."
  }
}

# The variables below are any, because Terraform silently drops misspelled settings
# from a variable with an object type. config.tf and organization.tf set the types.

variable "repository_defaults" {
  description = "Settings for every repository, unless var.repository_overrides or the repository sets them. Set in defaults.repository.auto.tfvars."
  type        = any
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.repository_defaults), local.per_repository_settings)) == 0
    error_message = "repository_defaults can't contain ${join(" or ", local.per_repository_settings)}. Set them for each repository."
  }
}

variable "private_repository_defaults" {
  description = "Exceptions to var.repository_defaults for private and internal repositories. Set in defaults.repository.auto.tfvars."
  type        = any
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.private_repository_defaults), local.per_repository_settings)) == 0
    error_message = "private_repository_defaults can't contain ${join(" or ", local.per_repository_settings)}. Set them for each repository."
  }
}

variable "free_private_repository_defaults" {
  description = "Exceptions to var.repository_defaults for private repositories on GitHub Free, which doesn't offer these settings there. Set in defaults.repository.auto.tfvars."
  type        = any
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.free_private_repository_defaults), local.per_repository_settings)) == 0
    error_message = "free_private_repository_defaults can't contain ${join(" or ", local.per_repository_settings)}. Set them for each repository."
  }
}

variable "environment_defaults" {
  description = "Settings for every environment of a repository, unless the environment sets them. Set in defaults.environment.auto.tfvars."
  type        = any
  nullable    = false
}

variable "private_environment_defaults" {
  description = "Exceptions to var.environment_defaults for environments of private and internal repositories where GitHub only offers these settings on Enterprise. Set in defaults.environment.auto.tfvars."
  type        = any
  nullable    = false
}

variable "organization_defaults" {
  description = "Settings for the organization, unless var.organization sets them. Set in defaults.organization.auto.tfvars."
  type        = any
  nullable    = false
}

variable "free_organization_defaults" {
  description = "Exceptions to var.organization_defaults for organizations on GitHub Free. Set in defaults.organization.auto.tfvars."
  type        = any
  nullable    = false
}

variable "repositories" {
  description = "Settings of each managed repository, by name. modules/repository/variables.tf describes them. In addition, existing_ruleset_id is the ID of an existing branch ruleset to adopt, and environments has the settings of each deployment environment, by name. modules/environment/variables.tf describes those, with logins and team names in reviewer_users and reviewer_teams instead of IDs."
  type        = any
  default     = {}
  nullable    = false

  # Without this, a file without repositories would plan to archive every repository
  # in state. An organization may have no managed repositories, so there it is only a
  # warning, see outputs.tf. Skipped if var.owner is invalid, because the message uses it.
  validation {
    condition     = length(var.repositories) > 0 || local.manage_organization
    error_message = "No repositories are set for ${var.owner}. Applying this would archive every repository in its state."
  }
}

variable "repository_overrides" {
  description = "Settings for every repository in var.repositories that doesn't set them itself. They win over var.repository_defaults. A value is replaced as a whole, also if it is a list."
  type        = any
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.repository_overrides), local.per_repository_settings)) == 0
    error_message = "repository_overrides can't contain ${join(" or ", local.per_repository_settings)}. Set them for each repository."
  }
}

variable "organization" {
  description = "Settings of the organization. modules/organization/variables.tf describes them. In addition, existing_ruleset_id is the ID of an existing default-branch ruleset to adopt. The organization is only managed if this is set."
  type        = any
  default     = null
}

variable "workspace" {
  description = "For the tests only: the workspace to act as, whichever one is selected. Leave unset otherwise."
  type        = string
  default     = null
}

locals {
  workspace = coalesce(var.workspace, terraform.workspace)

  # Settings that repositories can't share. Rejected in the variables above that would.
  per_repository_settings = ["visibility", "existing_ruleset_id"]
}
