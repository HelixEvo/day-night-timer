# Apple app releases

## App versioning

- Include version changes in the same pull request as the app update. Set `MARKETING_VERSION` for a new public version and increment `CURRENT_PROJECT_VERSION` for each new build intended for upload. Keep the marketing version unchanged for another build of the same release.
- Edit both project configurations in `DayNightTimer.xcodeproj/project.pbxproj`. Keep the app and widget inheriting the same values for Debug and Release.
- Check the last uploaded build in App Store Connect when available, since Xcode can renumber builds during upload. Include the proposed version and build number in the PR description and flag any unverified numbering.
- Keep both version numbers unchanged for documentation-only changes.

## iCloud and release checks

- Keep the app usable offline and make sync opt-in. Sync private data only between installations of this app on the same iCloud account. Keep device-specific state local.
- Use the app's own CloudKit container and private database. Check the team and reuse the matching container before considering registration. Keep the widget on its App Group.
- When storage changes, update the [release checklist](README.md#icloud-release-checklist) in the same PR. Document what syncs, what stays local, the container, exact record and field names, types, indexes and any deployment steps. Preserve compatibility with existing records and older builds.
- Follow the [PR template](.github/pull_request_template.md) when opening a pull request. Distinguish schema changes from changes inside an existing field. Report any outstanding signing, Production or device checks explicitly.
- Verify the Production schema before TestFlight. Deploy only required schema changes and only with explicit approval. Leave merges and releases to the owner.

## App Store screenshots

- Keep `workflow_dispatch` as the sole trigger in [the screenshot workflow](.github/workflows/store-screenshots.yml) on every branch. Never add automatic triggers, even temporarily for verification.
- Leave capture and retries to the owner in **GitHub Actions → App Store screenshots → Run workflow**. Do not launch a capture as part of a build, PR, merge or release.
