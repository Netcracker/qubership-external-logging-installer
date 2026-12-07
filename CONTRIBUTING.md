# Contribution Guide

We'd love to accept patches and contributions to this project.
Please, follow these guidelines to make the contribution process easy and effective for everyone involved.

## Contributor License Agreement

You must sign the [Contributor License Agreement](https://pages.netcracker.com/cla-main.html) in order to contribute.

## Code of Conduct

Please make sure to read and follow the [Code of Conduct](CODE-OF-CONDUCT.md).

## Releases

The `version` in `galaxy.yml` is the version of the next release. To release it:

1. Check that `version` in `galaxy.yml` is the version to release. If it still names the last release, raise it in
   a pull request first. Use a minor version for new features and a major version for breaking changes.
2. Move the entries under `[Unreleased]` in `CHANGELOG.md` to a section for that version, with the release date.
3. Run the [Release workflow](.github/workflows/release.yaml) on `main` from the Actions tab. Turn on `dry-run` to
   build the archive without a tag or a release.

The workflow tags the commit with the bare version, such as `0.29.0`, drafts the GitHub release, attaches the
collection archive, and then publishes the release. The release notes list the pull requests merged since the last
release, grouped by their labels. If a run fails, open it and choose **Re-run all jobs**: the rerun builds the archive
again from the same commit, and reuses the tag and the draft release. **Re-run failed jobs** works only while the
archive of the first build is kept, for seven days.
