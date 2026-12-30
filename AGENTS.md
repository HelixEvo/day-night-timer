# App versioning

- Include version changes in the same pull request as the app update. Set `MARKETING_VERSION` for a new public version and increment `CURRENT_PROJECT_VERSION` for each new build intended for upload. Keep the marketing version unchanged for another build of the same release.
- Edit both project configurations in `DayNightTimer.xcodeproj/project.pbxproj`. Keep the app and widget inheriting the same values for Debug and Release.
- Check the last uploaded build in App Store Connect when available, since Xcode can renumber builds during upload. Include the proposed version and build number in the PR description and flag any unverified numbering.
