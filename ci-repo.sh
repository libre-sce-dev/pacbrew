#!/usr/bin/env bash

# Keeps a pacman repository in a GitHub release, and only builds what changed:
#   ./ci-repo.sh build ps4|ps5 [PACKAGE]...   builds into out/, not as root
#   ./ci-repo.sh check ps4|ps5                fails if anything would have to be built
#   ./ci-repo.sh publish FOLDER...            uploads what the builds left in these folders
#
# RELEASE_URL is where the files of the release are downloaded from. The release
# has a manifest.txt, with a line for each package: NAME FINGERPRINT VERSION SHA256 FILE

set -euo pipefail

# Raise to rebuild everything, e.g. for a new compiler
REBUILD=1

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
REPO_NAME=pacbrew

# Downloads a file of the release, or returns 1 when the release does not have it
fetch() {
    local code
    code=$(curl -sSL --retry 5 -o "$2" -w '%{http_code}' "${RELEASE_URL}/$1") || exit 1
    case "${code}" in
	200) return 0;;
	404) rm -f "$2"; return 1;;
	*) echo "Could not download $1: HTTP ${code}" >&2; exit 1;;
    esac
}

# Reads a recipe like makepkg --printsrcinfo, which takes minutes for all of them
recipe_info() (
    cd "$1"
    set +u
    source ./PKGBUILD
    echo "ver ${pkgver}"
    echo "rel ${pkgrel}"
    local list
    for list in pkgname provides; do
	declare -n values=${list}
	[ ${#values[@]} -eq 0 ] || printf 'name %s\n' "${values[@]}"
    done
    for list in depends makedepends; do
	declare -n values=${list}
	[ ${#values[@]} -eq 0 ] || printf 'need %s\n' "${values[@]}"
    done
)

build() {
    local platform=$1
    shift
    export PACBREW_PLATFORM=${platform}
    cd "${SCRIPT_DIR}"

    # In the order of their dependencies
    local PKGS
    eval "$(sed -n '/^PKGS=(/,/)/p' ci-libs.sh)"

    rm -rf out reused
    mkdir out reused

    local -A old_fingerprint old_version old_sum old_file
    local name fingerprint version sum file
    if fetch manifest.txt reused/manifest.txt; then
	while read -r name fingerprint version sum file; do
	    old_fingerprint[${name}]=${fingerprint}
	    old_version[${name}]=${version}
	    old_sum[${name}]=${sum}
	    old_file[${name}]=${file}
	done < reused/manifest.txt
    fi

    # Which folder a package comes from, and which packages a folder needs
    local pkg key value
    local -A folder needs recipe_version
    for pkg in "${PKGS[@]}"; do
	local info ver='' rel=''
	info=$(recipe_info "${pkg}")
	while read -r key value; do
	    case "${key}" in
		name) folder[${value%%[<>=]*}]=${pkg};;
		need) needs[${pkg}]+=" ${value%%[<>=]*}";;
		ver) ver=${value};;
		rel) rel=${value};;
	    esac
	done <<< "${info}"
	recipe_version[${pkg}]=${ver}-${rel}
    done

    # A package changes with its recipe, and with the packages it is built from
    local -A new_fingerprint
    local dep input
    for pkg in "${PKGS[@]}"; do
	input="${REBUILD} $(git rev-parse "HEAD:${pkg}" HEAD:platform.sh)"
	for dep in $(tr ' ' '\n' <<< "${needs[${pkg}]:-}" | sort -u); do
	    if [ -z "${folder[${dep}]:-}" ]; then
		echo "${pkg}: no recipe for ${dep}" >&2
		exit 1
	    elif [ -z "${new_fingerprint[${folder[${dep}]}]:-}" ]; then
		echo "${pkg}: must come after ${folder[${dep}]} in ci-libs.sh" >&2
		exit 1
	    fi
	    input+=" ${new_fingerprint[${folder[${dep}]}]}"
	done
	new_fingerprint[${pkg}]=$(sha256sum <<< "${input}" | cut -d' ' -f1)
    done

    # Only some packages: also take what they are built from
    local i
    if [ $# -gt 0 ]; then
	local -A wanted
	for pkg in "$@"; do
	    [ -n "${new_fingerprint[${pkg}]:-}" ] || { echo "No such package: ${pkg}" >&2; exit 1; }
	    wanted[${pkg}]=1
	done
	local selected=()
	for ((i = ${#PKGS[@]} - 1; i >= 0; i--)); do
	    pkg=${PKGS[i]}
	    [ -n "${wanted[${pkg}]:-}" ] || continue
	    selected=("${pkg}" "${selected[@]}")
	    for dep in ${needs[${pkg}]:-}; do
		wanted[${folder[${dep}]}]=1
	    done
	done
	PKGS=("${selected[@]}")
    fi

    # Packages after the last changed one are not needed here
    local last=-1
    for i in "${!PKGS[@]}"; do
	pkg=${PKGS[i]}
	name=${platform}-${pkg}
	[ "${pkg}" != sdk ] || name=sdk
	if [ "${old_fingerprint[${name}]:-}" != "${new_fingerprint[${pkg}]}" ]; then
	    echo "==> ${name}: changed"
	    last=${i}
	fi
    done
    echo "==> ${platform}: ${#PKGS[@]} packages checked"
    if [ -n "${CHECK_ONLY:-}" ]; then
	[ ${last} -lt 0 ]
	return
    fi

    for ((i = 0; i <= last; i++)); do
	pkg=${PKGS[i]}
	name=${platform}-${pkg}
	[ "${pkg}" != sdk ] || name=sdk
	version=${old_version[${name}]:-}

	if [ "${old_fingerprint[${name}]:-}" = "${new_fingerprint[${pkg}]}" ]; then
	    echo "==> ${name}: reusing ${version}"
	    file=${old_file[${name}]}
	    fetch "${file}" "reused/${file}" || { echo "${file} is missing from the release" >&2; exit 1; }
	    sha256sum --check --quiet <<< "${old_sum[${name}]}  reused/${file}"
	    sudo pacman --config pacman.conf --noconfirm -U "reused/${file}" > /dev/null
	    continue
	fi

	# Rebuilt only for its dependencies: 1.0-2 becomes 1.0-2.1, so that pacman upgrades it
	local recipe=${recipe_version[${pkg}]}
	cp "${pkg}/PKGBUILD" reused/PKGBUILD
	if [[ "${version}" = "${recipe}" || "${version}" = "${recipe}".* ]]; then
	    local suffix=${version#"${recipe}"}
	    suffix=${suffix#.}
	    sed -i "s/^pkgrel=.*/pkgrel=${recipe##*-}.$((${suffix:-0} + 1))/" "${pkg}/PKGBUILD"
	fi

	echo "==> ${name}: building"
	local result=0
	./ci-libs.sh "${platform}" "${pkg}" || result=$?
	cp reused/PKGBUILD "${pkg}/PKGBUILD"
	if [ ${result} -ne 0 ]; then
	    echo "==> ${name}: FAILED" >&2
	    exit 1
	fi

	local files=("${pkg}"/{"${platform}",libre-sce}-*.pkg.tar.*)
	for file in "${files[@]}"; do
	    [ -f "${file}" ] || continue
	    local built
	    built=$(pacman --config pacman.conf -Qp "${file}" | cut -d' ' -f2)
	    if [ -n "${version}" ] && [ "$(vercmp "${built}" "${version}")" -le 0 ]; then
		echo "==> ${name}: ${built} is not newer than the published ${version}, so pacman does not upgrade it" >&2
	    fi
	    # GitHub may rename files with other characters. Pacman does not mind the name.
	    local asset
	    asset=$(basename "${file}" | tr -c 'A-Za-z0-9._\n-' '_')
	    cp "${file}" "out/${asset}"
	    sum=$(sha256sum "${file}" | cut -d' ' -f1)
	    echo "${name} ${new_fingerprint[${pkg}]} ${built} ${sum} ${asset}" >> out/manifest.txt
	done
    done
}

check() {
    CHECK_ONLY=1 build "$1"
}

publish() {
    : "${RELEASE_TAG:?}"
    local work dir name fingerprint version sum file
    work=$(mktemp -d)
    local -A line previous
    local new=()

    touch "${work}/old.txt"
    if fetch manifest.txt "${work}/old.txt"; then
	while read -r name fingerprint version sum file; do
	    line[${name}]="${name} ${fingerprint} ${version} ${sum} ${file}"
	    previous[${file}]=1
	done < "${work}/old.txt"
    fi
    touch "${work}/old.txt"

    # Both builds may have the SDK: the first one counts
    local -A seen
    for dir in "$@"; do
	[ -f "${dir}/manifest.txt" ] || continue
	while read -r name fingerprint version sum file; do
	    [ -z "${seen[${name}]:-}" ] || continue
	    seen[${name}]=1
	    sha256sum --check --quiet <<< "${sum}  ${dir}/${file}"
	    cp "${dir}/${file}" "${work}/${file}"
	    line[${name}]="${name} ${fingerprint} ${version} ${sum} ${file}"
	    new+=("${file}")
	done < "${dir}/manifest.txt"
    done

    # Packages whose recipe is gone. NAME-VERSION-RELEASE-any.pkg.tar.gz is NAME to pacman.
    local PKGS pkg
    eval "$(sed -n '/^PKGS=(/,/)/p' "${SCRIPT_DIR}/ci-libs.sh")"
    local -A known
    for pkg in "${PKGS[@]}"; do
	known[${pkg}]=1 known[ps4-${pkg}]=1 known[ps5-${pkg}]=1
    done
    local removed=()
    for name in "${!line[@]}"; do
	[ -z "${known[${name}]:-}" ] || continue
	read -r _ _ _ _ file <<< "${line[${name}]}"
	removed+=("${file%-*-*-*}")
	unset "line[${name}]"
    done

    if [ ${#new[@]} -eq 0 ] && [ ${#removed[@]} -eq 0 ]; then
	echo "==> Nothing new to publish"
	return
    fi

    cd "${work}"
    if [ -s old.txt ]; then
	fetch ${REPO_NAME}.db ${REPO_NAME}.db.tar.gz || { echo "The release has no database" >&2; exit 1; }
	fetch ${REPO_NAME}.files ${REPO_NAME}.files.tar.gz || { echo "The release has no file list" >&2; exit 1; }
    fi
    if [ ${#removed[@]} -gt 0 ]; then
	echo "==> Removing ${removed[*]}"
	repo-remove ${REPO_NAME}.db.tar.gz "${removed[@]}"
    fi
    if [ ${#new[@]} -gt 0 ]; then
	repo-add ${REPO_NAME}.db.tar.gz "${new[@]}"
    fi
    printf '%s\n' "${line[@]}" | sort > manifest.txt

    # A release does not keep links
    mkdir upload
    cp -L ${REPO_NAME}.db ${REPO_NAME}.files manifest.txt upload/

    gh release view "${RELEASE_TAG}" > /dev/null 2>&1 ||
	gh release create "${RELEASE_TAG}" --prerelease --title "${RELEASE_TAG}" \
	   --notes "Pacman repository, updated by the repo workflow."

    # The database goes after the packages it names, and the manifest after all
    if [ ${#new[@]} -gt 0 ]; then
	gh release upload "${RELEASE_TAG}" --clobber "${new[@]}"
    fi
    gh release upload "${RELEASE_TAG}" --clobber upload/${REPO_NAME}.files upload/${REPO_NAME}.db
    gh release upload "${RELEASE_TAG}" --clobber upload/manifest.txt

    # Keeps the previous version of each package, for clients with an older database
    for name in "${!line[@]}"; do
	read -r _ _ _ _ file <<< "${line[${name}]}"
	previous[${file}]=1
    done
    gh release view "${RELEASE_TAG}" --json assets --jq '.assets[].name' > assets.txt
    while read -r file; do
	[[ "${file}" = *.pkg.tar.* ]] || continue
	[ -n "${previous[${file}]:-}" ] || gh release delete-asset "${RELEASE_TAG}" "${file}" --yes
    done < assets.txt
    echo "==> Published ${#new[@]} packages"
}

: "${RELEASE_URL:?}"
case "${1:-}" in
    build|check)
	[[ "${2:-}" = ps[45] ]] || { echo "Usage: $0 build ps4|ps5 [PACKAGE]..." >&2; exit 1; }
	"$@";;
    publish)
	"$@";;
    *)
	echo "Usage: $0 build ps4|ps5 [PACKAGE]... | check ps4|ps5 | publish FOLDER..." >&2
	exit 1;;
esac
