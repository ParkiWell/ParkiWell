# Branching and CI/CD

ParkiWell has two permanent branches, `main` and `develop`, and short-lived
branches for each piece of work.

| Branch | What it has | How it changes |
|---|---|---|
| `develop` | The work for the next release | Pull requests from `feat/...` and `fix/...` branches, and from Dependabot |
| `main` | The released code | A pull request from `develop`, or an urgent fix |

## From an idea to a release

1. Create a branch from `develop`, such as `feat/symptom-charts`.
2. Open a pull request into `develop` and merge it when the checks pass. Delete
   the branch after the merge.
3. Install the Android test build of `develop` and try the change on a phone.
4. When `develop` is ready for release, raise `version` in `pubspec.yaml` and
   open a pull request from `develop` into `main`. Use a merge commit, so that
   both branches keep the same history.
5. Tag the merge commit on `main` with the same version, such as `v1.2.0`. The
   tag starts the production build and creates a draft release on GitHub.
6. Bring `develop` up to date: `git push origin main:develop`.

An urgent fix for a released version starts from `main` as `fix/...` and goes
back into `main` with a pull request. Merge `main` into `develop` afterward.

## Workflows

| Workflow | When it runs | What it does |
|---|---|---|
| `pr-checks.yml` | Pull requests into `develop` and `main`, and every push to them | Public repository check, formatting, analysis, all tests, the database schema with its security tests, and builds for Android and iOS |
| `pr-checks.yml`, job "Test Build for Android" | Every push to `develop` | An APK for current Android phones, kept for 14 days |
| `build-production.yml` | A tag such as `v1.2.0`, or a manual start | Signed production builds, and a draft release for a tag |

The jobs of `pr-checks.yml` run at the same time, and the app tests are split into
three groups. A new test file joins one of them by itself. Gradle downloads and
compiled plugins are cached.

The production workflow stops when the tag is not on `main` or differs from
`version` in `pubspec.yaml`.

## Installing a test build

Open the latest run of "Pull Request Checks" for `develop` that passed, and
download `parkiwell-test-build-...` at the bottom of the page. Unpack it and open
the APK on the phone. It is an app of its own beside the store version. Each run
signs the APK with a new debug key, so delete the
previous test build first. This also deletes its records.

Test builds work without accounts until the GitHub environment `testing` has the
backend settings below.

## Settings in GitHub environments

`testing` is for the test builds, and `production` is for releases.

- Variable `BACKEND_PROVIDER`: `supabase` turns on accounts. Production builds
  require it.
- Secrets `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
- Variable `SUPABASE_AUTH_REDIRECT_URL`, when it differs from
  `com.parkiwell.app://login-callback/`.

`production` also needs these secrets for signing. The workflow fails without
them.

| Platform | Secrets |
|---|---|
| Android | `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` |
| iOS | `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILE_BASE64`, `APPLE_PROVISIONING_PROFILE_NAME`, `APPLE_TEAM_ID`, `KEYCHAIN_PASSWORD` |
