#!/usr/bin/env bash
set -euo pipefail

readonly ORG="lis-grasping"
# The private repositories that other repositories install, each with its own key
readonly PACKAGES=(
  graspkit
  graspsim
)
readonly REPOS=(
  graspdata
  graspsim
  graspdiff
  graspview
  graspbot
  egf
  se3dif
  vsigd
  dsdf
)

key_dir="$(mktemp -d)"
trap 'rm -rf "$key_dir"' EXIT

gh api --method PATCH "orgs/$ORG" -F deploy_keys_enabled_for_repositories=true --silent

for package in "${PACKAGES[@]}"; do
  key_repo="$ORG/$package"
  key_title="CI of the repositories that install $package"
  secret_name="${package^^}_DEPLOY_KEY"
  key_file="$key_dir/${package}_deploy_key"

  ssh-keygen -q -t ed25519 -N "" -C "$key_title" -f "$key_file"
  old_key_ids="$(gh repo deploy-key list -R "$key_repo" --json id,title \
    -q ".[] | select(.title == \"$key_title\") | .id")"
  for key_id in $old_key_ids; do
    gh repo deploy-key delete "$key_id" -R "$key_repo"
  done
  gh repo deploy-key add "$key_file.pub" -R "$key_repo" --title "$key_title"

  for repo in "${REPOS[@]}"; do
    # A repository reads itself with the token of its own run
    if [[ "$repo" == "$package" ]]; then
      continue
    fi
    gh secret set "$secret_name" -R "$ORG/$repo" < "$key_file"
  done

  gh repo deploy-key list -R "$key_repo"
done

for repo in "${REPOS[@]}"; do
  failed_runs="$(gh run list -R "$ORG/$repo" --branch develop --status failure \
    --json databaseId -q '.[].databaseId')"
  for run in $failed_runs; do
    gh run rerun "$run" --failed -R "$ORG/$repo"
  done
done
