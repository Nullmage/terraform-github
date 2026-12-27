variable "owner" {
  description = "GitHub user or organization that owns the managed resources. Must be the name of the selected workspace, so that one owner's settings are never applied to another owner's state."
  type        = string
  # Only so that a forgotten -var-file gives the error below instead of a prompt.
  default = null

  validation {
    condition     = var.owner != null
    error_message = "No owner is set. Pass the owner's file: terraform plan -var-file=\"owners/${replace(coalesce(var.workspace, terraform.workspace), "/^default$/", "<owner>")}.tfvars\""
  }

  validation {
    condition     = var.owner == null || var.owner == coalesce(var.workspace, terraform.workspace)
    error_message = "The owner is ${coalesce(var.owner, "unset")}, but the selected workspace is ${coalesce(var.workspace, terraform.workspace)}. Select the workspace named after the owner (terraform workspace select ${coalesce(var.owner, "unset")}), or pass another -var-file."
  }
}

# The variables below are any, because Terraform silently drops misspelled settings
# from a variable with an object type. config.tf and organization.tf set the types.

variable "repository_defaults" {
  description = "Settings for every repository, unless var.repository_overrides or the repository sets them. Set in defaults.auto.tfvars."
  type        = any
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.repository_defaults), ["visibility", "existing_ruleset_id"])) == 0
    error_message = "repository_defaults can't contain visibility or existing_ruleset_id. Set them for each repository."
  }
}

variable "organization_defaults" {
  description = "Settings for the organization, unless var.organization sets them. Set in defaults.auto.tfvars."
  type        = any
  nullable    = false
}

variable "repositories" {
  description = "Settings of each managed repository, by name. modules/repository/variables.tf describes them. In addition, existing_ruleset_id is the ID of an existing branch ruleset to adopt."
  type        = any
  default     = {}
  nullable    = false

  # Without this, a file without repositories would plan to archive every repository
  # in state. An organization may have no managed repositories, so there it is only a
  # warning, see outputs.tf.
  validation {
    condition     = length(var.repositories) > 0 || var.organization != null || var.owner == null
    error_message = "No repositories are set for ${coalesce(var.owner, "unset")}. Applying this would archive every repository in its state."
  }
}

variable "repository_overrides" {
  description = "Settings for every repository in var.repositories that doesn't set them itself. They win over var.repository_defaults. A value is replaced as a whole, also if it is a list."
  type        = any
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.repository_overrides), ["visibility", "existing_ruleset_id"])) == 0
    error_message = "repository_overrides can't contain visibility or existing_ruleset_id. Set them for each repository."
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
