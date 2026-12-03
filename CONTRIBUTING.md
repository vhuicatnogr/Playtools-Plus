# Contributing to PlayTools Plus

Bug reports, feature ideas, translations, and code changes are welcome. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Before you start

Search [open issues](https://github.com/vhuicatnogr/Playtools-2.0/issues) for related work. Use **Bug report** for reproducible problems and **Feature request** for new ideas. For a large change, open a feature request first so we can discuss the workflow and scope. Send security reports through the process in [SECURITY.md](SECURITY.md).

## Build and test

Follow the [build guide](docs/BUILDING.md) to build the framework. See the [input guide](docs/INPUT_GUIDE.md) for the editor and profile behavior.

From the repository root, run the checks relevant to your change:

```sh
python3 scripts/verify_project.py
python3 -m unittest discover -s scripts/tests -v
python3 scripts/test_input_models.py
```

The last command runs the native Swift model tests on macOS. Use `--check-only` if you can only validate the test harness. For editor and input changes, try the affected workflow in a game and note your macOS, PlayCover, and PlayTools versions. When changing profile handling, try opening and saving an existing profile.

## Open a pull request

Keep the change focused. Describe what changed, why, and how you verified it. Link any related issue and include a screenshot or short clip for visible changes. Mention any checks you couldn't run so reviewers know what to verify.
