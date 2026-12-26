terraform {
  # 1.7+: `for_each` on `import` blocks (conditional adoption).
  # 1.9+: required by modules/repository.
  required_version = ">= 1.9"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }

  # State is local by default. For shared or long-lived use, switch to a
  # remote backend with locking, e.g. one of:
  #
  # backend "s3" {
  #   bucket       = "my-terraform-state"
  #   key          = "github/terraform.tfstate"
  #   region       = "eu-north-1"
  #   use_lockfile = true
  # }
  #
  # cloud {
  #   organization = "my-org"
  #   # A workspace is named after the GitHub owner it manages (see config.tf).
  #   workspaces { tags = ["github"] }
  # }
}
