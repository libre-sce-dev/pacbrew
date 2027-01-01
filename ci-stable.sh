#!/usr/bin/env bash

# Copies the packages of the testing release to the stable one, without building them again:
#   ./ci-stable.sh collect FOLDER   downloads and checks the packages, and bundles them
#   ./ci-stable.sh release FOLDER   uploads what collect left in the folder

set -euo pipefail

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
REPO_NAME=pacbrew

: "${TESTING_URL:?}" "${STABLE_URL:?}"

# Downloads $1 to $2, or returns 1 when it does not exist
fetch() {
    local code
    code=$(curl -sSL --retry 5 -o "$2" -w '%{http_code}' "$1") || exit 1
    case "${code}" in
	200) return 0;;
	404) rm -f "$2"; return 1;;
	*) echo "Could not download $1: HTTP ${code}" >&2; exit 1;;
    esac
}

# Says what the release changes, for whoever has to approve it
summary() {
    local folder=$1 name version sum file changes=0
    local -A old_version old_sum
    if fetch "${STABLE_URL}/manifest.txt" old.txt; then
	while read -r name _ version sum _; do
	    old_version[${name}]=${version}
	    old_sum[${name}]=${sum}
	done < old.txt
	rm old.txt
    fi

    echo "| Package | Stable | New |"
    echo "|---|---|---|"
    while read -r name _ version sum file; do
	local old=${old_version[${name}]:-} note=''
	unset "old_version[${name}]"
	[ "${old_sum[${name}]:-}" != "${sum}" ] || continue
	if [ -n "${old}" ] && [ "$(vercmp "${version}" "${old}")" -le 0 ]; then
	    note=' **not newer, so pacman does not upgrade it**'
	fi
	echo "| ${name} | ${old:--} | ${version}${note} |"
	changes=$((changes + 1))
    done < "${folder}/manifest.txt"
    for name in "${!old_version[@]}"; do
	echo "| ${name} | ${old_version[${name}]} | removed |"
	changes=$((changes + 1))
    done
    echo
    echo "${changes} changes"
}

collect() {
    local folder=$1 platform name version sum file
    mkdir -p "${folder}"

    # Stable must have all packages, as the recipes are now
    for platform in ps4 ps5; do
	RELEASE_URL="${TESTING_URL}" "${SCRIPT_DIR}/ci-repo.sh" check ${platform} ||
	    { echo "The testing release is not up to date: run the repo workflow first" >&2; exit 1; }
    done

    fetch "${TESTING_URL}/manifest.txt" "${folder}/manifest.txt" || { echo "There is no testing release" >&2; exit 1; }
    while read -r name _ version sum file; do
	fetch "${TESTING_URL}/${file}" "${folder}/${file}" || { echo "${file} is missing from the testing release" >&2; exit 1; }
	sha256sum --check --quiet <<< "${sum}  ${folder}/${file}"
    done < "${folder}/manifest.txt"

    # What the workflows of other projects download: the SDK with the packages for one console
    local root
    for platform in ps4 ps5; do
	root=$(mktemp -d)
	mkdir -p "${root}/var/lib/pacman"
	sudo pacman --config "${SCRIPT_DIR}/pacman.conf" --root "${root}" --noconfirm \
	     -U "${folder}"/libre-sce-sdk-*.pkg.tar.* "${folder}/${platform}"-*.pkg.tar.* > /dev/null
	sudo tar czf "${folder}/${platform}-dev.tar.gz" -C "${root}" opt/libre-sce-sdk
	sudo chmod 644 "${folder}/${platform}-dev.tar.gz"
	sudo rm -rf "${root}"
    done

    summary "${folder}" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

release() {
    : "${RELEASE_TAG:?}"
    cd "$1"

    local name fingerprint version sum file
    local packages=() new=()
    local -A old_sum keep
    if fetch "${STABLE_URL}/manifest.txt" old.txt; then
	while read -r name fingerprint version sum file; do
	    old_sum[${file}]=${sum}
	    keep[${file}]=1
	done < old.txt
    fi
    while read -r name fingerprint version sum file; do
	sha256sum --check --quiet <<< "${sum}  ${file}"
	packages+=("${file}")
	keep[${file}]=1
	[ "${old_sum[${file}]:-}" = "${sum}" ] || new+=("${file}")
    done < manifest.txt

    if [ -f old.txt ] && cmp -s old.txt manifest.txt; then
	echo "==> Nothing new to release"
	return
    fi

    # A release does not keep links
    repo-add --quiet ${REPO_NAME}.db.tar.gz "${packages[@]}"
    mkdir upload
    cp -L ${REPO_NAME}.db ${REPO_NAME}.files upload/

    # Not the latest release before it is complete, as other projects download from that
    gh release view "${RELEASE_TAG}" > /dev/null 2>&1 ||
	gh release create "${RELEASE_TAG}" --prerelease --title "${RELEASE_TAG}" --notes "Being uploaded."

    # The database goes after the packages it names, and the manifest after all
    if [ ${#new[@]} -gt 0 ]; then
	gh release upload "${RELEASE_TAG}" --clobber "${new[@]}"
    fi
    gh release upload "${RELEASE_TAG}" --clobber ps4-dev.tar.gz ps5-dev.tar.gz
    gh release upload "${RELEASE_TAG}" --clobber upload/${REPO_NAME}.files upload/${REPO_NAME}.db
    gh release upload "${RELEASE_TAG}" --clobber manifest.txt
    gh release edit "${RELEASE_TAG}" --prerelease=false --latest \
       --notes "Pacman repository, updated by the stable workflow. Last built from ${GITHUB_SHA:-a local copy}."

    # Keeps the previous version of each package, for clients with an older database
    gh release view "${RELEASE_TAG}" --json assets --jq '.assets[].name' > assets.txt
    while read -r file; do
	[[ "${file}" = *.pkg.tar.* ]] || continue
	[ -n "${keep[${file}]:-}" ] || gh release delete-asset "${RELEASE_TAG}" "${file}" --yes
    done < assets.txt
    echo "==> Released, with ${#new[@]} new packages"
}

case "${1:-}:${2:-}" in
    collect:?*|release:?*)
	"$1" "$2";;
    *)
	echo "Usage: $0 collect|release FOLDER" >&2
	exit 1;;
esac
