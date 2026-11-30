#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

repo=$GITHUB_REPOSITORY
sha=$GITHUB_SHA
test "$GITHUB_REF" = refs/heads/main || fail 'Select main for a release.'
test "$(git rev-parse HEAD)" = "$sha" || fail 'Checkout does not match the CI revision.'

case "$GITHUB_EVENT_NAME" in
  push)
    git cat-file -e "$RELEASE_BEFORE^{commit}"
    [[ -f RELEASE_VERSION ]] || exit 0
    if git diff --quiet "$RELEASE_BEFORE" "$sha" -- RELEASE_VERSION; then
      exit 0
    fi
    ;;
  workflow_dispatch)
    [[ "$RELEASE_EXPECTED_COMMIT" == "$sha" ]] || fail 'Enter the full current main commit SHA.'
    ;;
  *) fail 'Unsupported release trigger.' ;;
esac

version=$(cat RELEASE_VERSION)
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] ||
  fail 'RELEASE_VERSION must contain a stable version such as 0.1.0.'
tag=v$version
archive=workflow-hosting-with-komodo-$version.tar.gz
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

assert_current_main() {
  remote_main=$(git ls-remote --exit-code origin refs/heads/main)
  [[ "$remote_main" == "$sha"$'\t'refs/heads/main ]] ||
    fail 'main moved. Review and test the new release revision before publishing.'
}

assert_current_main
git archive --format=tar --prefix="workflow-hosting-with-komodo-$version/" "$sha" |
  gzip -n > "$scratch/$archive"
(cd "$scratch" && sha256sum "$archive" > SHA256SUMS)

releases=$(gh api --paginate "repos/$repo/releases" | jq -sc --arg tag "$tag"   '[.[][] | select(.tag_name == $tag)]')
count=$(jq length <<< "$releases")
if [[ "$count" == 0 ]]; then
  tag_ref=$(git ls-remote origin "refs/tags/$tag")
  [[ -z "$tag_ref" ]] || fail "$tag already exists. Check the existing tag before publishing."
  gh release create "$tag" "$scratch/$archive" "$scratch/SHA256SUMS" \
    --repo "$repo" --target "$sha" --title "$version" --generate-notes --draft
elif [[ "$count" != 1 ]]; then
  fail "More than one release entry matches $tag."
fi

metadata=$(gh release view "$tag" --repo "$repo" --json targetCommitish,isDraft,assets)
jq -e --arg sha "$sha" --arg archive "$archive"   '.targetCommitish == $sha and ([.assets[].name] | sort) == ([$archive, "SHA256SUMS"] | sort)'   <<< "$metadata" >/dev/null || fail 'Release target or assets differ. Review the existing release before retrying.'

if jq -e '.isDraft' <<< "$metadata" >/dev/null; then
  mkdir "$scratch/draft"
  gh release download "$tag" --repo "$repo" --dir "$scratch/draft"
  cmp "$scratch/$archive" "$scratch/draft/$archive"
  cmp "$scratch/SHA256SUMS" "$scratch/draft/SHA256SUMS"
  assert_current_main
  gh release edit "$tag" --repo "$repo" --draft=false
fi

tag_ref=$(git ls-remote --exit-code origin "refs/tags/$tag")
[[ "$tag_ref" == "$sha"$'\t'"refs/tags/$tag" ]] || fail 'Published tag does not resolve to the tested commit.'
mkdir "$scratch/public"
for asset in "$archive" SHA256SUMS; do
  curl --fail --silent --show-error --location --retry 4 --retry-all-errors --max-time 60 \
    --output "$scratch/public/$asset" "https://github.com/$repo/releases/download/$tag/$asset"
  cmp "$scratch/$asset" "$scratch/public/$asset"
done
printf 'Verified public release %s at %s\n' "$tag" "$sha"
