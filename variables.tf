variable "owner" {
  description = "GitHub user or organization that owns the managed resources. Only used in the default workspace; any other workspace manages the owner it is named after."
  type        = string
}

variable "repositories_path" {
  description = "Directory with one <repository>.yml file per managed repository, relative to this directory. Only used in the default workspace."
  type        = string
  default     = "repos"
}

variable "organization_file" {
  description = "File with the organization's settings, relative to this directory. The organization is only managed if the file exists. Only used in the default workspace."
  type        = string
  default     = "organization.yml"
}

variable "owners_path" {
  description = "Directory with one <owner>/ directory per named workspace, relative to this directory. Each contains repos/ and, optionally, organization.yml."
  type        = string
  default     = "owners"
}

variable "workspace" {
  description = "For the tests only: the workspace to act as, whichever one is selected. Leave unset otherwise."
  type        = string
  default     = null
}
