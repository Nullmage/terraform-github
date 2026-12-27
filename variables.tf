variable "owner" {
  description = "GitHub user or organization that owns the managed resources. Must be the name of the selected workspace, so that one owner's settings are never applied to another owner's state."
  type        = string

  validation {
    condition     = var.owner == coalesce(var.workspace, terraform.workspace)
    error_message = "The owner is ${var.owner}, but the selected workspace is ${coalesce(var.workspace, terraform.workspace)}. Select the workspace named after the owner (terraform workspace select ${var.owner}), or pass another -var-file."
  }
}

# The next three are any, because Terraform silently drops misspelled settings from
# a variable with an object type. config.tf and organization.tf set the types.

variable "repositories" {
  description = "Settings of each managed repository, by name. modules/repository/variables.tf describes them. In addition, existing_ruleset_id is the ID of an existing branch ruleset to adopt."
  type        = any
  default     = {}
  nullable    = false
}

variable "repository_defaults" {
  description = "Settings for every repository in var.repositories that doesn't set them itself. A value is replaced as a whole, also if it is a list."
  type        = any
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(keys(var.repository_defaults), ["visibility", "existing_ruleset_id"])) == 0
    error_message = "repository_defaults can't contain visibility or existing_ruleset_id. Set them for each repository."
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
