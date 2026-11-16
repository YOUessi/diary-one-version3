# Xcode Project Guard

This guard protects the accepted Diary One Xcode project structure from silent
replacement by a stale Xcode session or another writer.

## Protected authority

- Protected file: `DiaryOne.xcodeproj/project.pbxproj`
- Earlier accepted App baseline commit: `309ed5affa86c00ee6c63aa98a78ff34a7b32647`
- Earlier accepted Git object: `ae3be2c20da15c7ad22bfbfb723b914acf1b8129`
- Current authorized input checkpoint: `APP-ENG-118` (supersedes the launch configuration of `APP-ENG-035`; prior shared-source structure is preserved)
- Current scoped change record: `docs/checkpoints/APP-ENG-118-launchscreen-2026-10-23.md`; integration owner records the commit when this reviewed change is committed.
- Drift incident: `APP-ENG-019`

The exact accepted SHA-256 is stored in `accepted_project_state.sha256`.

## Normal workflow

1. Close and reopen the Diary One project in Xcode after an external tool changes
   project structure. If Xcode reports an external change, reload the version on
   disk unless an owner-approved project edit is intentionally in progress.
2. Run `./scripts/check_xcode_project_guard.sh` before tests, builds and commits.
3. Keep one writer per checkout. Other tasks must use a separate Git worktree or
   remain read-only.
4. Never commit `xcuserdata`; it is per-user Xcode state, not shared project state.

## Authorized project-structure change

Changing the protected file is allowed only after an owner-approved numbered App
engineering checkpoint defines the reason and intended diff. After both App
schemes and tests pass, update the accepted checksum in the same reviewed change
and record the new commit and checksum in a superseding checkpoint.

Do not update the checksum merely to make a failed guard pass.

## Current authorized structure

APP-ENG-118 adds one shared launch-only xcconfig reference and connects it to
Debug / Release in both App targets. Four target-level automatic empty launch
dictionary overrides are removed so the explicit black launch dictionary is
retained. This checksum was accepted after both schemes built in Debug and
Release, runtime tests verified the compiled black color in both appearances,
and final explicitly installed frontend-review UI tests passed. No test target,
signing, bundle identity, version default or feature flag was changed in the
project. Exact before evidence and the new checksum are in that checkpoint.

The Build 2 integration change adds exactly one shared synchronized source root,
`DiaryOneProductIntegration`, to both App targets. The structure was accepted only
after both schemes built, the complete test bundle compiled, and the consumer
binary scan found no internal importer or pipeline symbols.
