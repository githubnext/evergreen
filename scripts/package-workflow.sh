#!/usr/bin/env bash

set -euo pipefail

readonly SOURCE_REPO="githubnext/evergreen"
readonly REQUIRED_GH_AW_VERSION="v0.83.2"
readonly SKILLS=("evergreen-diagnose" "evergreen-repair")

run_gh_aw() {
  if [[ -n "${GH_AW_BIN:-}" ]]; then
    "${GH_AW_BIN}" "$@"
  else
    gh aw "$@"
  fi
}

ROOT="$(git rev-parse --show-toplevel)"
cd "${ROOT}"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "error: commit or stash changes before packaging the workflow" >&2
  exit 1
fi

actual_version="$(run_gh_aw version 2>&1 | awk '{print $NF}')"
if [[ "${actual_version}" != "${REQUIRED_GH_AW_VERSION}" ]]; then
  echo "error: expected gh-aw ${REQUIRED_GH_AW_VERSION}, found ${actual_version}" >&2
  exit 1
fi

head_sha="$(git rev-parse HEAD)"
temp_root="$(mktemp -d)"
trap 'rm -rf -- "${temp_root}"' EXIT

checkout="${temp_root}/repo"
git clone --quiet --no-hardlinks "${ROOT}" "${checkout}"
git -C "${checkout}" checkout --quiet --detach "${head_sha}"
git -C "${checkout}" remote set-url origin "https://github.com/${SOURCE_REPO}.git"

workflow="${checkout}/workflows/evergreen.md"
ruby - "${workflow}" <<'RUBY'
path = ARGV.fetch(0)
text = File.read(path)

%w[evergreen-diagnose evergreen-repair].each do |skill|
  pattern = %r{^(\s*-\s*)githubnext/evergreen/\.github/skills/#{Regexp.escape(skill)}@[0-9a-f]{40}(\s*(?:#.*)?)$}
  abort "expected one qualified pin for #{skill}" unless text.scan(pattern).length == 1

  text.sub!(pattern, "\\1.github/skills/#{skill}\\2")
end

File.write(path, text)
RUBY

package_dir="${checkout}/packaged"
mkdir -p "${package_dir}/shared"
cp -R "${checkout}/workflows/shared/evergreen" "${package_dir}/shared/evergreen"

(
  cd "${checkout}"
  run_gh_aw add ./workflows/evergreen.md \
    --dir packaged \
    --name evergreen \
    --force \
    --no-gitattributes \
    --no-security-scanner
)

generated_workflow="${package_dir}/evergreen.md"
ruby -e 'path = ARGV.fetch(0); text = File.binread(path); File.binwrite(path, text.end_with?("\n") ? text : "#{text}\n")' "${generated_workflow}"

for skill in "${SKILLS[@]}"; do
  expected="  - ${SOURCE_REPO}/.github/skills/${skill}@${head_sha}"
  if ! grep -Fqx "${expected}" "${generated_workflow}"; then
    echo "error: gh-aw did not generate the expected ${skill} pin" >&2
    exit 1
  fi
done

cp "${generated_workflow}" "${ROOT}/workflows/evergreen.md"
run_gh_aw compile --dir workflows --validate --strict --approve --no-check-update

echo "Packaged Evergreen runtime skills at ${SOURCE_REPO}@${head_sha}"
