# 113 • Windows private file ownership

## Evidence

The [initial Windows probe](https://github.com/maprisma/maprisma/actions/runs/52749251124) confirmed that new ordinary files belonged to the Administrators group. The account SID differed from the default owner. The same run failed 52 of 82 tests across provider configuration, model choice and history. Windows uses the creating token's [default owner](https://learn.microsoft.com/en-us/windows/win32/secauthz/owner-of-a-new-object) when no owner is specified.

The fix specifies the account SID at creation. It retains the protected ACL and the private reader's ownership check. An existing file belonging to another principal is still rejected. No migration or ownership change runs against existing profiles.

## Round 1 (Antigravity, 2026-12-30, 949a767c)

CLEAN for native configuration creation and the initial ownership fixtures.

## Round 2 (Antigravity, 2026-12-30, working tree based on 0019c295)

1. **Medium** `test/provider_config_test.dart:841` A normally created test parent can belong to Administrators on an elevated runner.
   > Fixed in 4b748eef. Create the private fixture directory explicitly.
2. **Low** `test/windows_config_owner_test.dart:12` The test title suggested coverage of a backup file beyond its actual checks.
   > Fixed in 949a767c. The title now describes directory and replacement file checks.
3. **Medium** `test/provider_config_test.dart:1078` Shell expansion can alter helper arguments and prompt bytes.
   > Fixed in 4b748eef. The Windows test compiles a local Dart helper and passes the arguments and input directly.

## Round 3 (Antigravity, 2026-12-30, 949a767c)

CLEAN for private history replacement and the check that files owned by another principal remain untouched.

## Round 4 (Antigravity, 2026-12-30, working tree based on 0019c295)

1. **Medium** `test/provider_config_test.dart:1079` Helper compilation assumed a fixed working directory and SDK location.
   > Fixed in 4b748eef. Resolve the fixture through the package URI and fall back to Dart on PATH when necessary.
2. **Low** `test/windows_config_owner_test.dart:61` Fixture setup assumed a local app data path and a particular environment spelling.
   > Fixed in 949a767c and 4b748eef. The owner test uses system temp. The helper accepts case variants of the system root variable.
3. **Medium** `test/provider_config_test.dart:842` The Windows refusal check covered reading only.
   > Fixed in 4b748eef. Exercise change planning too, including a writable file, writable parent and junction.
4. **Medium** `test/windows_config_owner_test.dart:42` The mismatch test could silently pass when a runner created a user-owned file.
   > Fixed in 949a767c. A separate test reports a skip when no different owner is available. The elevated runner exercises the refusal.

## Rounds 5 and 6 (Antigravity, 2026-12-30, 949a767c and 4b748eef)

CLEAN for the revised tests and lock file handling. CLEAN for the bounded wait for the real worker on cold Windows runners.

## Validation

- Linux passed all 82 focused tests, 874 Flutter tests with one platform skip, 1,462 Python tests with resource warnings, type checking, 69 differential cases and compiled transport validation. The combined check stopped at four parallel Project Center failures with 1,050 passes and six skips. All four passed serially. The remaining gates ran separately. Core analysis passed. Flutter analysis reported 157 informational deprecations.
- The [first successful focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52750759160) passed all 84 tests. The Linux fixture checks a 23-hour Berlin day. The Windows VM ignores the process TZ override, so Windows checks the previous calendar day using its system zone.
- [Final Windows verification](https://github.com/maprisma/maprisma/actions/runs/52751089836) passed all 85 targeted tests, including the independent group-owner refusal case. The runner confirmed that new ordinary files were group-owned.
- [Windows core suite](https://github.com/maprisma/maprisma/actions/runs/52750885045) recorded 870 passes, 20 skips and 147 failures. The only difference from the final focused code is the worker test's bounded startup wait. Separate suites still report three Ask AI provider failures and a KoboldCpp unload failure. The largest remaining groups are usage refresh and feature plugins, each with 12 failures.
