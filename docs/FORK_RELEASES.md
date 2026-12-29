# Releases for iTvX/stats

The default branch `master` publishes through `.github/workflows/release.yaml`. Each successful build is signed with Developer ID, notarized by Apple, stapled, verified by Gatekeeper, and uploaded as `Stats.dmg` and `Stats.zip` with `SHA256SUMS` and the project license. The DMG includes an Applications shortcut. Both Apple silicon and Intel slices are required.

The project keeps the upstream version in the main app target's `MARKETING_VERSION`. Fork releases add a two-digit revision to its patch number: builds of upstream 3.1.6 are 3.1.601, 3.1.602 and so on, and the first build after merging 3.1.7 is 3.1.701. An upstream x.y.0 starts at x.y.51. If the version already exists as a tag on this fork, the workflow increments the highest patch version. Fork tags therefore never share a name with an upstream tag, and merging a new upstream version needs no version edit. Build numbers use a UTC timestamp. Tags are created only after verification passes.

Run a full validation without publishing:

```sh
gh workflow run release.yaml --repo iTvX/stats --ref master -f validate_only=true
```

Run a release manually:

```sh
gh workflow run release.yaml --repo iTvX/stats --ref master -f validate_only=false
```

The dedicated runner uses label `stats-local`. Its service starts in the logged-in user's macOS session. Its private `.env` supplies `SIGN_IDENTITY`, `SIGN_TEAM_ID`, `KEYCHAIN_DB`, `KEYCHAIN_PASSWORD_FILE`, `NOTARY_PROFILE`, and `NOTARY_KEYCHAIN`. These point to the existing Mac Switch signing setup on this Mac. Keep that Keychain and password file available; changing them requires updating both runners' private environment. The password file is read only to unlock the Keychain, and never printed. The runner's job-start hook admits only iTvX's own pushes, manual runs, and same-repository pull requests.

Build logs and notarization receipts remain under ignored `build/`. The workflow does not install or launch the app, reset privacy permissions, change preferences, or modify the live menu bar. Initial installation is manual because upstream builds trust a different signing identity.

Local CI also runs `python3 Kit/scripts/run-performance-tests.py --products build/CI/Build/Products/Release` after building. The core suites cover reader scheduling, energy samples, chart history and gap handling, and disk activity. They compile the production sources with stand-ins for storage and remote delivery. The disk suite reads the real volumes and mounts, renames and detaches a temporary disk image. Running without `--products` runs only these suites; the release workflow does that before archiving.

With `--products`, the script also tests shared chart data, selective GPU property reads, Mini and Stack redraws, and line charts from the built Kit framework, and reads real process and energy data once. These suites run in temporary, windowless bundles with separate test preference domains that are cleared before and after each suite. They never launch Stats or read its preferences or database.

Stats queries the GitHub Releases API for iTvX/stats and downloads the signed `Stats.dmg`. Its installer rejects a replacement app signed by a different team. The app, widget, SMC helper, and SMC tool use this fork's signing team. App and widget share the same version/build and application group. Upstream service and donation links are retained where they are unrelated to app distribution.
