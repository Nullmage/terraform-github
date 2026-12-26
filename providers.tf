# Authentication: the provider reads GITHUB_TOKEN from the environment.
#   PowerShell: $env:GITHUB_TOKEN = gh auth token
#   bash:       export GITHUB_TOKEN="$(gh auth token)"
provider "github" {
  owner = local.owner
}
