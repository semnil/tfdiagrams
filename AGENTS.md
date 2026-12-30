# AGENTS.md

## Conventions

- **Override of the language rule in the global rules' `rules-documents.md`**: this file is written entirely in English, and each document is maintained in English at its path with a Japanese version beside it as `<name>.ja.md`

## Commands

Poetry project (Python `^3.12`). The commands CI runs:

```bash
poetry install --no-interaction   # install deps into the Poetry venv
poetry run pytest -q              # run tests
poetry build                      # build sdist + wheel into dist/
```

Rendering a diagram also needs the Graphviz `dot` binary on PATH (pydot shells out to it); install it separately (e.g. `brew install graphviz`).

## Architecture

CLI `tfdot` turns `terraform graph` DOT output into an image:

- `tfdiagrams/console/__init__.py` — `main`, the `tfdot` entry point (argparse flags `-n -T -o -e`; reads a file argument, else stdin).
- `tfdiagrams/generate.py` — `Diagram` parses the DOT with pydot, swaps each node for a `diagrams` library icon, and writes the image through Graphviz (`prog='dot'`).
- `tfdiagrams/resources.py` — `RESOURCES_MAP`: a large static dict mapping a Terraform resource type (e.g. `aws_instance`) to a `diagrams` class path (e.g. `aws.compute.EC2Instance`), or `None` for no icon. `generate.py` resolves a value `v` as `eval('diagrams.' + v + '()')`, so a malformed value raises at render time. `tests/test_resources.py` resolves every value and fails when the installed `diagrams` lacks an icon.

## Gotchas

- The version lives in two files that must stay in sync: `version` in `pyproject.toml` and the `ARG TFDIAGRAMS_VERSION` default in `Dockerfile`. `tests/test_tfdiagrams.py::test_dockerfile_default_version` fails if they drift — bump both together. For the full release flow, see README.md "Release".
- **Override of the global rules' `rules-ci.md`, which keeps CI from writing to a pull request branch**: opening a PR triggers the `Example` workflow (`.github/workflows/workflow.yml`), which rebuilds `example/count/graph.png` from your branch and pushes the update back onto the branch (commit and push are skipped for Dependabot). It pushes that one file, with the token of a GitHub App, so the checks run again on the commit it adds.
- `release-watch.yml` releases a Terraform or diagrams update by comparing `Dockerfile` and `pyproject.toml` with the latest tag. The `hashicorp/terraform` base image is therefore a full `X.Y.Z` tag: with `X.Y`, a Terraform patch release changes no file and starts no release.
- `release-watch.yml` and the `Example` workflow share a GitHub App (the variable `APP_ID` and the secret `PRIVATE_KEY`), which needs write access to Contents and to Pull requests.
- `release.yml` keeps its file name and its `release` environment: the PyPI trusted publisher names both, and renaming either stops the upload.
- Rebase merging is disabled in the repository settings. `tag-release.yml` finds a version bump by comparing the tested commit with its first parent, and relies on that parent being the previous tip of master.
- tfdiagrams is a product, not a study repository: users install the PyPI package and the Docker images. Treat a security alert as one that may reach released users: find where the affected component is used (the PyPI install, the published Docker images, CI or release tooling), and check the fix in what each of those places installs. A `poetry.lock` update reaches CI, not a user's `pip install` and not the image, which installs the package from PyPI (`Dockerfile`).
- The documents describe tfdiagrams as it is. Closed decisions, what was turned down and what led to them are not written in this repository.
