variable "owner" {
  description = "GitHub user or organization that owns the managed resources."
  type        = string
}

variable "repositories_path" {
  description = "Directory with one <repository>.yml file per managed repository, relative to this directory."
  type        = string
  default     = "repos"
}
