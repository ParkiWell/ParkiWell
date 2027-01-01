# Contributing to ParkiWell

Thank you for your interest in contributing to ParkiWell.

## Development Setup

### Prerequisites

- Flutter 3.44.0, as pinned in `.fvmrc`. It includes Dart
- Android Studio with JDK 17, or Xcode with CocoaPods
- Git

### Getting Started

1. Fork the repository
2. Clone your fork:
   ```bash
   git clone https://github.com/YOUR_USERNAME/ParkiWell.git
   cd ParkiWell
   ```
3. Add the upstream remote:
   ```bash
   git remote add upstream https://github.com/ParkiWell/ParkiWell.git
   ```
4. Install dependencies:
   ```bash
   flutter pub get
   ```
5. Run the app:
   ```bash
   flutter run \
     --dart-define=BACKEND_PROVIDER=supabase \
     --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
     --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY \
     --dart-define=SUPABASE_AUTH_REDIRECT_URL=com.parkiwell.app://login-callback/
   ```

   Or copy `.env.example` to `.env.local`, fill in your values, and run
   `./scripts/run-backend.sh` (or `flutter run --dart-define-from-file=.env.local`).
   Without any defines the app runs in local-only mode with no cloud sync.

### Backend Setup

1. Create a Supabase project at [supabase.com](https://supabase.com)
2. Run `supabase/schema.sql` via the SQL editor (idempotent — safe to re-run)
3. Optional: run `supabase/seed.sql` for demo data
4. Enable the auth providers you need (email, Google, Apple) and add
   `com.parkiwell.app://login-callback/` to the allowed redirect URLs

Full backend guide: `docs/BACKEND_SETUP.md`. The signing secrets for releases are
listed in `docs/BRANCHING_AND_CI.md`.

## Branch Strategy

Two branches are permanent:

- `main` has the released code. Releases are tags on `main`.
- `develop` has the work for the next release. Every merge produces an Android
  test build.

Your own branch starts from `develop` and goes back into it with a pull request.
Use `feat/...` for a feature and `fix/...` for a bug fix.
[docs/BRANCHING_AND_CI.md](docs/BRANCHING_AND_CI.md) describes releases, urgent
fixes, and the workflows.

### Creating a Branch

```bash
git checkout develop
git pull upstream develop
git checkout -b feat/your-feature-name
```

## Code Standards

### Formatting

- Run `dart format lib/` before committing
- Use 2-space indentation
- Maximum line length of 80 characters

### Naming Conventions

- Files: `snake_case.dart`
- Classes: `PascalCase`
- Variables/Functions: `camelCase`
- Constants: `camelCase` or `SCREAMING_SNAKE_CASE`
- Private members: `_prefixedWithUnderscore`

### Code Organization

```
lib/
├── community/       # Posts, comments, resources, and urgent help
├── config/          # Environment/backend configuration
├── home/            # Home and its order
├── legal/           # Terms, privacy, and consent
├── Main/            # Main tab screens
├── Manage/          # Symptom + medication flows
├── motion_coach/    # Exercises with the camera, and their reports
├── profile/         # Profile and account
├── Recovery/        # Practice videos and sessions
├── screens/         # Intro/splash and shared entry screens
├── services/        # Cloud backend, offline queue, encryption, reminders
├── settings/        # Settings, backup, and restore
├── singleton.dart   # Singleton: the state of the app, as screens use it
├── state/           # The parts behind Singleton
├── summary/         # The health summary as PDF and CSV
├── theme/           # Theme and color system
├── utils/           # Utility functions
└── widgets/         # Reusable UI components
```

Screens and tests use `Singleton()` and never the classes in `lib/state`.
`Singleton` passes each call to the class that owns the state:

| File in `lib/state` | Owns |
|---|---|
| `account_state.dart` | Who uses this device, and which account may receive their records |
| `account_lifecycle.dart` | Setup, sign-in, profile changes, sign-out, and account deletion |
| `health_records.dart` | The records in memory, their stored form, and the insights from them |
| `practice_log.dart` | Practice videos, finished sessions, and weekly goals |
| `record_changes.dart` | Each change that a person makes to a record |
| `change_queue.dart` | The entries of the offline queue |
| `record_sync.dart` | The order in which memory, cache, queue, and account change |
| `backup_service.dart` | Writing a backup file and comparing one with the records |
| `motion_backup.dart` | Motion Coach results in the account |
| `community_store.dart` | The feed, unfinished text, the display name, and blocked members |
| `sync_status.dart` | The connection, and what is known about the last backup |

## Pull Request Process

1. Ensure your code passes all checks (same as CI):
   ```bash
   bash scripts/check-public-repo.sh
   dart format --set-exit-if-changed lib test
   flutter analyze --fatal-infos
   flutter test
   ```

2. Update documentation if needed
   - Backend changes: update `docs/BACKEND_SETUP.md` and `supabase/schema.sql`
   - Content source updates: update `docs/CONTENT_SOURCES.md`

3. Create a pull request with:
   - Clear title describing the change
   - Description of what and why
   - Link to related issues
   - Screenshots for UI changes

4. Wait for CI checks to pass

5. Request review from maintainers

## Commit Messages

Use clear, descriptive commit messages:

```
type: short description

Longer description if needed.

Closes #123
```

Types:
- `feat`: New feature
- `fix`: Bug fix
- `docs`: Documentation
- `style`: Formatting (no code change)
- `refactor`: Code restructuring
- `test`: Adding tests
- `chore`: Maintenance tasks

## Testing

- Write tests for new features
- Ensure existing tests pass
- Run tests locally before pushing:
  ```bash
  flutter test
  ```

## Questions?

Open an issue for questions or discussions about contributing.
