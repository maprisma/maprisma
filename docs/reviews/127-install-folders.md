# 127 Choose an installation folder

## Round 1 (Antigravity, 2026-12-30, diff from 67a73591 through 48abefbb)

1. **Minor** `flutter_app/lib/main.dart:5469` Choosing a rejected agent directory dismissed the card with a generic action failure.
   > Fixed in bed0dd1e. The previous location and commands stay together. The card reports that the folder is unavailable and allows another selection.
2. **Minor** `packages/maprisma_core/lib/src/installers.dart:508` An unreadable owner directory passed the permissions check and failed during listing.
   > Fixed in bed0dd1e. Check read, write and search permissions before listing the destination.

## Round 2 (Antigravity, 2026-12-30, fixes in bed0dd1e)

CLEAN. The second review covered rejected folders, directory permissions, the sandboxed Jan extraction and the launcher.

## Linux validation

- All 26 focused core checks passed. Both updated end-to-end review tests passed, including retry and service choices. The live inventory check passed. The full Flutter run before the final fixes passed 889 tests with one skip.
- The release-mode development preview and bundle check passed. Core analysis and offline type checking passed. Flutter analysis reported informational Material import deprecations.
- The full core run reported 15 failures. Thirteen also failed at babb8f98. The project lifecycle and lock tests passed on a separate rerun. All five failures in the 1,462-test Python run and the subagent scan comparison mismatch also reproduced at babb8f98.
- The manual translation checker reported eight older sections out of date across translations. The updated installation section passed.
- Real Jan and KoboldCpp installs used a shared drive. Both services answered loopback requests. Ollama was restored while retaining the existing user configuration. No model downloads or generation tests.
