#!/usr/bin/env bash
# Runs the two run steps of release-watch.yml in fixture repositories, each a clone of a local bare repository, with a
# fake gh and sleep, and asserts the exit status, the outputs, what is pushed and the gh calls made.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
workflow="$root/.github/workflows/release-watch.yml"
compare_step="Compare the release inputs with the latest tag"
open_step="Open the version bump and turn its auto-merge on"
compare_script=$(yq ".jobs.bump.steps[] | select(.name == \"${compare_step}\") | .run" "$workflow")
open_script=$(yq ".jobs.bump.steps[] | select(.name == \"${open_step}\") | .run" "$workflow")
for script in "$compare_script" "$open_script"; do
  if [ -z "$script" ] || [ "$script" = "null" ]; then
    echo "a step this test runs was not found in ${workflow} (job bump)" >&2
    exit 1
  fi
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
count=0
failures=0

# new_case <name>: a repository whose master holds release 0.5.9 of Terraform 1.17.3 and diagrams ^0.25.1.
new_case() {
  count=$((count + 1))
  name="$1"
  dir="$work/case${count}"
  mkdir -p "$dir/bin" "$dir/temp"
  git init -q --bare -b master "$dir/origin.git"
  git clone -q "$dir/origin.git" "$dir/run" 2> /dev/null
  git -C "$dir/run" checkout -q -B master
  mkdir -p "$dir/run/.github/scripts"
  cp "$root/.github/scripts/release_watch.py" "$dir/run/.github/scripts/"
  problems=()
  : > "$dir/gh.log"
  : > "$dir/output"
  echo '[]' > "$dir/prs.json"
  release 0.5.9 1.17.3 '"^0.25.1"'
  git -C "$dir/run" tag 0.5.9
}
# release <version> <terraform tag> <diagrams requirement> commits a tree holding them to master.
release() {
  printf '[tool.poetry]\nname = "fixture"\nversion = "%s"\n\n[tool.poetry.dependencies]\npython = "^3.12"\ndiagrams = %s\n' \
    "$1" "$3" > "$dir/run/pyproject.toml"
  printf 'FROM hashicorp/terraform:%s AS base\n\nFROM base\nARG TFDIAGRAMS_VERSION=%s\n' "$2" "$1" > "$dir/run/Dockerfile"
  git -C "$dir/run" add -A
  git -C "$dir/run" commit -q --allow-empty -m "release $1"
  git -C "$dir/run" push -q origin master
}
run_step() {
  cat > "$dir/bin/gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$1 \$2" >> "$dir/gh.log"
args=("\$@")
option() { for ((i = 0; i < \${#args[@]}; i++)); do if [ "\${args[\$i]}" = "\$1" ]; then printf '%s' "\${args[\$((i + 1))]}"; fi; done; }
case "\$1 \$2" in
  "pr list") jq -r "\$(option --jq)" "$dir/prs.json" ;;
  "api users/app[bot]") if [ -e "$dir/no-bot" ]; then echo null; else echo 42; fi ;;
  "auth setup-git") ;;
  "pr create") option --title > "$dir/title"; option --body > "$dir/body"; option --head > "$dir/head"; echo https://example.invalid/pull/7 ;;
  "pr merge")
    printf '%s\n' "\$*" > "$dir/merge"
    if [ "\$(grep -c '^pr merge' "$dir/gh.log")" -le "$(cat "$dir/merge-failures" 2> /dev/null || echo 0)" ]; then
      echo "GraphQL: Something went wrong" >&2; exit 1
    fi
    ;;
  *) echo "unexpected gh call: \$*" >&2; exit 2 ;;
esac
EOF
  printf '#!/usr/bin/env bash\n' > "$dir/bin/sleep"
  chmod +x "$dir/bin/gh" "$dir/bin/sleep"
  printf '%s\n' "$1" > "$dir/step.sh"
  status=0
  out=$(cd "$dir/run" && PATH="$dir/bin:$PATH" GITHUB_OUTPUT="$dir/output" CHANGES="$dir/temp/changes.md" GH_TOKEN=unused \
    APP_SLUG=app GITHUB_RUN_ID=100 GITHUB_RUN_ATTEMPT=1 GITHUB_SERVER_URL=https://example.invalid GITHUB_REPOSITORY=o/r \
    bash --noprofile --norc -eo pipefail "$dir/step.sh" 2>&1 < /dev/null) || status=$?
}
equal() { if [ "$2" != "$3" ]; then problems+=("$1: expected [$2], got [$3]"); fi; }
fails_with() {
  if [ "$status" -eq 0 ]; then problems+=("expected a failure"); fi
  if [[ "$out" != *"::error::"*"$1"* ]]; then problems+=("no ::error:: with \"$1\""); fi
}
pushed() { git -C "$dir/origin.git" for-each-ref --format='%(refname:strip=2)' refs/heads | grep -vx master || true; }
end_case() {
  if [ "${#problems[@]}" -eq 0 ]; then
    echo "ok   ${name}"
  else
    failures=$((failures + 1))
    echo "FAIL ${name}"
    printf '     %s\n' "${problems[@]}"
    printf '%s\n' "$out" | tail -n 12 | sed 's/^/     | /'
  fi
}

# compare_case <name> <version> <terraform> <diagrams> <expected changes>
compare_case() {
  new_case "$1"
  release "$2" "$3" "$4"
  run_step "$compare_script"
  equal status 0 "$status"
  equal output "$(if [ -n "$5" ]; then echo changed=true; fi)" "$(cat "$dir/output")"
  equal changes "$5" "$(cat "$dir/temp/changes.md")"
  end_case
}
# shellcheck disable=SC2016 # The backquotes are Markdown.
terraform_line='- `hashicorp/terraform`: `1.17.3` in 0.5.9, `1.17.4` now'
# shellcheck disable=SC2016
diagrams_line='- `diagrams`: `^0.25.1` in 0.5.9, `^0.26.0` now'
compare_case "unchanged inputs release nothing" 0.5.9 1.17.3 '"^0.25.1"' ''
compare_case "a Terraform update is a change" 0.5.9 1.17.4 '"^0.25.1"' "$terraform_line"
compare_case "a diagrams update is a change" 0.5.9 1.17.3 '"^0.26.0"' "$diagrams_line"
compare_case "both updates are listed" 0.5.9 1.17.4 '"^0.26.0"' "$terraform_line"$'\n'"$diagrams_line"

new_case "the latest tag is the highest X.Y.Z, not the last by name"
release 0.5.10 1.17.4 '"^0.25.1"'
git -C "$dir/run" tag 0.5.10
git -C "$dir/run" tag v9.0.0
run_step "$compare_script"
equal status 0 "$status"
equal output '' "$(cat "$dir/output")"
end_case

new_case "a version without a tag fails, with or without a change"
release 0.5.10 1.17.3 '"^0.25.1"'
run_step "$compare_script"
fails_with "the version in pyproject.toml is 0.5.10 and the latest tag is 0.5.9"
equal output '' "$(cat "$dir/output")"
end_case

new_case "a Dockerfile without the Terraform base image fails"
echo 'FROM alpine' > "$dir/run/Dockerfile"
run_step "$compare_script"
fails_with "has 0 hashicorp/terraform base images"
end_case

new_case "an open version bump of an earlier run fails"
release 0.5.9 1.17.4 '"^0.25.1"'
echo '[{"number":7,"headRefName":"release-watch/0.5.10-1-1","isCrossRepository":false}]' > "$dir/prs.json"
run_step "$compare_script"
fails_with "the version bump of an earlier run is still open: #7"
equal output '' "$(cat "$dir/output")"
end_case

new_case "other pull requests, a fork's with the branch name included, do not stop it"
release 0.5.9 1.17.4 '"^0.25.1"'
echo '[{"number":7,"headRefName":"release-watch/x","isCrossRepository":true},{"number":8,"headRefName":"topic","isCrossRepository":false}]' > "$dir/prs.json"
run_step "$compare_script"
equal status 0 "$status"
equal output changed=true "$(cat "$dir/output")"
end_case

new_case "the bump changes only the version, and its pull request gets auto-merge at the pushed commit"
echo "$terraform_line" > "$dir/temp/changes.md"
run_step "$open_script"
equal status 0 "$status"
branch=release-watch/0.5.10-100-1
equal branch "$branch" "$(pushed)"
equal head "$branch" "$(cat "$dir/head")"
equal title 'chore: bump version to 0.5.10' "$(cat "$dir/title")"
if [[ "$(cat "$dir/body")" != *"$terraform_line"* ]]; then problems+=("the body does not list the change"); fi
equal diff $'-ARG TFDIAGRAMS_VERSION=0.5.9\n+ARG TFDIAGRAMS_VERSION=0.5.10\n-version = "0.5.9"\n+version = "0.5.10"' \
  "$(git -C "$dir/origin.git" diff -U0 master "$branch" | grep '^[-+][^-+]')"
equal author '42+app[bot]@users.noreply.github.com' "$(git -C "$dir/run" config user.email)"
equal merge "pr merge https://example.invalid/pull/7 --auto --merge --match-head-commit $(git -C "$dir/origin.git" rev-parse "$branch")" \
  "$(cat "$dir/merge")"
end_case

for failed in 2 3; do
  new_case "auto-merge that fails ${failed} times"
  echo "$failed" > "$dir/merge-failures"
  echo "$terraform_line" > "$dir/temp/changes.md"
  run_step "$open_script"
  equal calls 3 "$(grep -c '^pr merge' "$dir/gh.log")"
  if [ "$failed" -eq 3 ]; then fails_with "could not turn auto-merge on"; else equal status 0 "$status"; fi
  end_case
done

new_case "versions that differ between the two files push nothing"
sed -e 's/=0.5.9/=0.5.8/' "$dir/run/Dockerfile" > "$dir/Dockerfile"
cp "$dir/Dockerfile" "$dir/run/Dockerfile"
echo "$terraform_line" > "$dir/temp/changes.md"
run_step "$open_script"
# shellcheck disable=SC2016
fails_with 'Dockerfile has 0 lines `ARG TFDIAGRAMS_VERSION=0.5.9`'
equal branch '' "$(pushed)"
equal pyproject 'version = "0.5.9"' "$(grep '^version' "$dir/run/pyproject.toml")"
end_case

new_case "an unreadable bot id pushes nothing"
touch "$dir/no-bot"
echo "$terraform_line" > "$dir/temp/changes.md"
run_step "$open_script"
fails_with "could not read the user id of app[bot]"
equal branch '' "$(pushed)"
end_case

if [ "$failures" -gt 0 ]; then
  echo "${failures} of ${count} cases failed"
  exit 1
fi
echo "all ${count} cases passed"
