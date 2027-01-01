#!/usr/bin/env python3
"""
Keeps pacman repositories in GitHub releases, and only builds what changed.

The repo workflow builds packages for the testing release:
  ci-repo.py build ps4|ps5 [PACKAGE]...  builds changed packages into out/, not as root
  ci-repo.py publish FOLDER...           uploads what the builds left in these folders

The stable workflow copies them to the stable release, without building them again:
  ci-repo.py prepare FOLDER              saves the state of testing, and shows what is new
  ci-repo.py promote FOLDER              uploads the packages of that state

Each release has a manifest.txt that says what is in it, see Package below.
"""

import hashlib
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

from dataclasses import dataclass
from pathlib import Path
from typing import NamedTuple


# Raise to rebuild everything, e.g. for a new compiler
REBUILD = 1

ROOT = Path(__file__).resolve().parent
PACKAGES = ROOT / "packages"
REPOSITORY = "libresce-sdk"  # the section in pacman.conf, and the name of the databases
DATABASES = [f"{REPOSITORY}.files", f"{REPOSITORY}.db"]
PACMAN = ["pacman", "--config", str(ROOT / "pacman.conf")]


class Package(NamedTuple):
    """A package in a release, and a line in its manifest."""
    name: str         # the folder of its recipe, after the console: ps5-zlib, or only sdk
    fingerprint: str  # changes when it has to be built again
    version: str      # 1.4-1
    sha256: str
    file: str


@dataclass
class Recipe:
    """A folder in packages/, for one console."""
    name: str          # as in Package
    folder: str
    version: str       # as in the PKGBUILD
    needs: list        # the folders it is built from
    fingerprint: str


def run(*command, **kwargs):
    return subprocess.run(command, check=True, **kwargs)


def output(*command, **kwargs):
    return run(*command, stdout=subprocess.PIPE, text=True, **kwargs).stdout


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


# ---------------------------------------------------------------- Releases

def download(release, file, folder):
    """Downloads a file of a release, and returns False when it does not exist."""
    url = "/".join([os.environ["GITHUB_SERVER_URL"], os.environ["GITHUB_REPOSITORY"],
                    "releases/download", release, file])
    path = Path(folder, file)
    status = output("curl", "-sSL", "--retry", "5", "-o", path, "-w", "%{http_code}", url)
    if status == "200":
        return True
    path.unlink(missing_ok=True)
    if status == "404":
        return False
    sys.exit(f"Could not download {url}: HTTP {status}")


def download_package(release, package, folder):
    if not download(release, package.file, folder):
        sys.exit(f"{package.file} is missing from the {release} release")
    if sha256(Path(folder, package.file)) != package.sha256:
        sys.exit(f"{package.file} in the {release} release is not the one in its manifest")


def read_manifest(folder):
    """The packages in a folder by name. Empty, when it has no manifest."""
    path = Path(folder, "manifest.txt")
    lines = path.read_text().splitlines() if path.exists() else []
    packages = [Package(*line.split()) for line in lines]
    return {package.name: package for package in packages}


def write_manifest(folder, packages):
    lines = sorted(" ".join(package) + "\n" for package in packages.values())
    Path(folder, "manifest.txt").write_text("".join(lines))


def published(release):
    """The packages in a release by name. Empty, when there is no release yet."""
    with tempfile.TemporaryDirectory() as folder:
        # GitHub may not find a file for a moment after an upload. That is not a new release.
        if not download(release, "manifest.txt", folder) and download(release, DATABASES[0], folder):
            sys.exit(f"The {release} release has no manifest.txt, try again in a few minutes")
        return read_manifest(folder)


def upload(release, folder, files, old, new):
    """Uploads packages, and the databases and manifest in the folder that go with them."""
    def gh(command, *args):
        return output("gh", "release", command, release, *args, cwd=folder)

    if subprocess.run(["gh", "release", "view", release], capture_output=True).returncode:
        gh("create", "--title", release, "--notes", "", "--latest=false",
           *(["--prerelease"] if release == "testing" else []))

    # The databases go after the packages they name, and the manifest after all
    for group in (files, DATABASES, ["manifest.txt"]):
        if group:
            gh("upload", "--clobber", *group)
    gh("edit", "--notes", "Pacman repository, last updated from commit " + os.environ["GITHUB_SHA"])

    # Keeps the previous version of each package, for users with an older database
    keep = {package.file for package in [*old.values(), *new.values()]}
    for file in gh("view", "--json", "assets", "--jq", ".assets[].name").split():
        if ".pkg.tar." in file and file not in keep:
            print(f"==> Deleting {file}")
            gh("delete-asset", file, "--yes")
    print(f"==> Uploaded {len(files)} packages to {release}")


# ---------------------------------------------------------------- Recipes

def package_list():
    """The folders in ci-libs.sh, in the order of their dependencies."""
    script = (ROOT / "ci-libs.sh").read_text()
    return re.search(r"^PKGS=\((.*?)\)", script, re.MULTILINE | re.DOTALL)[1].split()


def package_name(platform, folder):
    return "sdk" if folder == "sdk" else f"{platform}-{folder}"  # both consoles share the SDK


def read_recipe(platform, folder):
    """The version of a recipe, the packages it provides, and those it needs."""
    # makepkg --printsrcinfo does this too, but takes minutes for all of them
    lines = output("bash", "-c", """
        source ./PKGBUILD
        echo "${pkgver}-${pkgrel}"
        echo "${pkgname}" "${provides[@]}"
        echo "${depends[@]}" "${makedepends[@]}"
    """, cwd=PACKAGES / folder, env={**os.environ, "PACBREW_PLATFORM": platform}).splitlines()
    version, provides, needs = lines
    without_versions = [{re.split("[<>=]", name)[0] for name in names.split()} for names in (provides, needs)]
    return version, *without_versions


def read_recipes(platform):
    """All recipes by folder, in the order of their dependencies."""
    recipes = {}
    provider = {}  # the folder that each package comes from
    for folder in package_list():
        version, provides, needs = read_recipe(platform, folder)
        missing = needs - provider.keys()
        if missing:
            sys.exit(f"{folder} needs {', '.join(missing)}, which must come before it in ci-libs.sh")

        # A package changes with its recipe, and with the packages it is built from
        needed = [provider[name] for name in sorted(needs)]
        sources = output("git", "rev-parse", f"HEAD:packages/{folder}", "HEAD:packages/platform.sh", cwd=ROOT)
        text = " ".join([str(REBUILD), sources.strip(), *(recipes[other].fingerprint for other in needed)])
        fingerprint = hashlib.sha256(f"{text}\n".encode()).hexdigest()

        recipes[folder] = Recipe(package_name(platform, folder), folder, version, needed, fingerprint)
        provider.update(dict.fromkeys(provides, folder))
    return recipes


def with_needed(recipes, folders):
    """Only these recipes, and those they are built from."""
    wanted = set(folders)
    unknown = wanted - recipes.keys()
    if unknown:
        sys.exit(f"No such package: {', '.join(unknown)}")
    for folder in reversed(recipes):
        if folder in wanted:
            wanted.update(recipes[folder].needs)
    return {folder: recipe for folder, recipe in recipes.items() if folder in wanted}


def is_current(recipe, packages):
    return recipe.name in packages and packages[recipe.name].fingerprint == recipe.fingerprint


# ---------------------------------------------------------------- The repo workflow

def rebuild_version(version, old_version):
    """
    The version for a recipe whose own version is published already, as pacman only
    upgrades to a newer one: 1.0-2 becomes 1.0-2.1, and then 1.0-2.2.
    """
    if old_version == version:
        return f"{version}.1"
    if old_version.startswith(f"{version}."):
        return f"{version}.{int(old_version.removeprefix(f'{version}.')) + 1}"
    return version


def build_package(platform, recipe, old_version, out):
    """Builds and installs a package, and returns what goes in the manifest."""
    pkgbuild = PACKAGES / recipe.folder / "PKGBUILD"
    original = pkgbuild.read_text()
    release = rebuild_version(recipe.version, old_version).rpartition("-")[2]
    try:
        pkgbuild.write_text(re.sub("^pkgrel=.*", f"pkgrel={release}", original, flags=re.MULTILINE))
        run(ROOT / "ci-libs.sh", platform, recipe.folder)
    except subprocess.CalledProcessError:
        sys.exit(f"==> {recipe.name}: FAILED")
    finally:
        pkgbuild.write_text(original)

    [built] = pkgbuild.parent.glob("libre-sce-*.pkg.tar.*" if recipe.name == "sdk" else f"{platform}-*.pkg.tar.*")
    file = re.sub("[^A-Za-z0-9._-]", "_", built.name)  # GitHub may rename files with other characters
    shutil.copy(built, out / file)
    version = output(*PACMAN, "-Qp", built).split()[1]
    return Package(recipe.name, recipe.fingerprint, version, sha256(built), file)


def build(platform, *folders):
    recipes = read_recipes(platform)
    if folders:
        recipes = with_needed(recipes, folders)
    old = published("testing")
    changed = [folder for folder in recipes if not is_current(recipes[folder], old)]
    print(f"==> {platform}: {len(changed)} of {len(recipes)} packages to build: {' '.join(changed)}")

    out = ROOT / "out"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    new = {}
    for folder, recipe in recipes.items():
        if len(new) == len(changed):
            break  # nothing that is left needs the other packages
        package = old.get(recipe.name)
        if folder in changed:
            print(f"==> {recipe.name}: building")
            new[recipe.name] = build_package(platform, recipe, package.version if package else "", out)
            write_manifest(out, new)  # now, as the next package may fail
        else:
            print(f"==> {recipe.name}: reusing {package.version}")
            with tempfile.TemporaryDirectory() as temp:
                download_package("testing", package, temp)
                run("sudo", *PACMAN, "--noconfirm", "-U", Path(temp, package.file), stdout=subprocess.DEVNULL)


def publish(*folders):
    old = published("testing")
    with tempfile.TemporaryDirectory() as work:
        built = {}
        for folder in folders:
            for package in read_manifest(folder).values():
                if package.name not in built:  # both consoles may have built the SDK
                    shutil.copy(Path(folder, package.file), work)
                    built[package.name] = package

        names = {package_name(platform, folder) for platform in ("ps4", "ps5") for folder in package_list()}
        removed = [package for package in old.values() if package.name not in names]
        new = {name: package for name, package in {**old, **built}.items() if name in names}
        if new == old:
            print("==> Nothing new to publish")
            return

        if old:
            for database in DATABASES:
                if not download("testing", database, work):
                    sys.exit(f"The testing release has no {database}")
                Path(work, database).rename(Path(work, f"{database}.tar.gz"))
        files = [package.file for package in built.values()]
        if removed:
            # the file is NAME-VERSION-RELEASE-any.pkg.tar.gz
            run("repo-remove", f"{REPOSITORY}.db.tar.gz", *(package.file.rsplit("-", 3)[0] for package in removed), cwd=work)
        if files:
            run("repo-add", f"{REPOSITORY}.db.tar.gz", *files, cwd=work)
        write_manifest(work, new)
        upload("testing", work, files, old, new)


# ---------------------------------------------------------------- The stable workflow

def prepare(folder):
    Path(folder).mkdir(exist_ok=True)
    for file in ["manifest.txt", *DATABASES]:
        if not download("testing", file, folder):
            sys.exit(f"The testing release has no {file}: run the repo workflow first")
    new = read_manifest(folder)

    # Stable must have all packages, as the recipes are now
    for platform in ("ps4", "ps5"):
        outdated = [recipe.name for recipe in read_recipes(platform).values() if not is_current(recipe, new)]
        if outdated:
            sys.exit(f"Run the repo workflow first, testing is not up to date: {' '.join(outdated)}")
    with tarfile.open(Path(folder, f"{REPOSITORY}.db")) as database:
        if len([entry for entry in database if entry.isdir()]) != len(new):
            sys.exit("The testing release is being updated, try again later")

    # Shown on the page of the workflow run, for whoever has to approve it
    old = published("stable")
    rows = ["| Package | Stable | New |", "|---|---|---|"]
    for name in sorted(old.keys() | new.keys()):
        before = old[name].version if name in old else "-"
        after = new[name].version if name in new else "removed"
        if old.get(name) != new.get(name):
            if name in old and name in new and int(output("vercmp", after, before)) <= 0:
                after += " **not newer, so pacman does not upgrade it**"
            rows.append(f"| {name} | {before} | {after} |")
    summary = "\n".join([*rows, "", f"{len(rows) - 2} changes"])
    print(summary)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as file:
        file.write(summary + "\n")


def promote(folder):
    old = published("stable")
    new = read_manifest(folder)
    if new == old:
        print("==> Nothing new to release")
        return
    have = {(package.file, package.sha256) for package in old.values()}
    changed = [package for package in new.values() if (package.file, package.sha256) not in have]
    for package in changed:
        download_package("testing", package, folder)
    upload("stable", folder, [package.file for package in changed], old, new)


if __name__ == "__main__":
    sys.stdout.reconfigure(line_buffering=True)  # in order with the output of other programs
    match sys.argv[1:]:
        case ["build", "ps4" | "ps5" as platform, *folders]:
            build(platform, *folders)
        case ["publish", _, *_]:
            publish(*sys.argv[2:])
        case ["prepare", folder]:
            prepare(folder)
        case ["promote", folder]:
            promote(folder)
        case _:
            sys.exit(__doc__.strip())
