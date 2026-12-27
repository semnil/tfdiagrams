"""Release inputs watched by release-watch.yml: the Terraform base image and the diagrams requirement.

python3 .github/scripts/release_watch.py changes
    Prints one line for each input that differs between the working tree and the latest X.Y.Z tag, and nothing when
    none does. Exits 1 with an ::error:: line when the version in pyproject.toml is not that tag, or when an input
    cannot be read.
python3 .github/scripts/release_watch.py bump
    Raises the patch version in pyproject.toml and in the TFDIAGRAMS_VERSION default of Dockerfile, and prints the new
    version. Exits 1 with an ::error:: line, writing neither file, when the two do not hold the same X.Y.Z version once.
"""

import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path

RELEASE_VERSION = re.compile(r"([0-9]+)\.([0-9]+)\.([0-9]+)")


class WatchError(Exception):
    pass


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True, timeout=60).stdout


def poetry_table(pyproject):
    try:
        return tomllib.loads(pyproject)["tool"]["poetry"]
    except (tomllib.TOMLDecodeError, KeyError, TypeError) as err:
        raise WatchError(f"no [tool.poetry] in pyproject.toml: {err!r}") from err


def latest_tag():
    tags = [match for match in map(RELEASE_VERSION.fullmatch, git("tag", "--list").splitlines()) if match]
    if not tags:
        raise WatchError("no X.Y.Z tag")
    return max(tags, key=lambda match: tuple(map(int, match.groups()))).group()


def inputs(where, pyproject, dockerfile):
    images = re.findall(r"^FROM hashicorp/terraform:(\S+)", dockerfile, re.MULTILINE)
    if len(images) != 1:
        raise WatchError(f"Dockerfile {where} has {len(images)} hashicorp/terraform base images, not 1")
    requirement = poetry_table(pyproject).get("dependencies", {}).get("diagrams")
    if requirement is None:
        raise WatchError(f"pyproject.toml {where} does not require diagrams")
    if not isinstance(requirement, str):
        requirement = json.dumps(requirement, sort_keys=True)
    return {"hashicorp/terraform": images[0], "diagrams": requirement}


def changes():
    pyproject = Path("pyproject.toml").read_text()
    version = poetry_table(pyproject).get("version")
    tag = latest_tag()
    if version != tag:
        raise WatchError(
            f"the version in pyproject.toml is {version} and the latest tag is {tag}: "
            f"tag-release.yml tags a version bump when CI passes on its merge to master"
        )
    current = inputs("in the working tree", pyproject, Path("Dockerfile").read_text())
    released = inputs(f"at {tag}", git("show", f"refs/tags/{tag}:pyproject.toml"),
                      git("show", f"refs/tags/{tag}:Dockerfile"))
    for name, value in current.items():
        if value != released[name]:
            print(f"- `{name}`: `{released[name]}` in {tag}, `{value}` now")


def bump():
    pyproject = Path("pyproject.toml").read_text()
    version = poetry_table(pyproject).get("version")
    match = RELEASE_VERSION.fullmatch(str(version))
    if not match:
        raise WatchError(f"the version in pyproject.toml is {version!r}, not X.Y.Z")
    major, minor, patch = map(int, match.groups())
    bumped = f"{major}.{minor}.{patch + 1}"
    written = {}
    for path, line in (("pyproject.toml", 'version = "{}"'), ("Dockerfile", "ARG TFDIAGRAMS_VERSION={}")):
        text, count = re.subn(rf"^{re.escape(line.format(version))}$", line.format(bumped),
                              Path(path).read_text(), flags=re.MULTILINE)
        if count != 1:
            raise WatchError(f"{path} has {count} lines `{line.format(version)}`, not 1")
        written[path] = text
    for path, text in written.items():
        Path(path).write_text(text)
    print(bumped)


def main(argv):
    commands = {"changes": changes, "bump": bump}
    if len(argv) != 1 or argv[0] not in commands:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        commands[argv[0]]()
    except WatchError as err:
        print(f"::error::{' '.join(str(err).splitlines())}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
