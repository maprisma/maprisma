# 144 · Desktop clients and temporary local sessions

## Round 1 (Antigravity, 2026-12-31, commit aa1fb707)

1. **Major** `packages/maprisma_core/lib/src/action_rules.dart:353`. Launching Claude Desktop checked the client ID `claude` but missed a rule denying the desktop add-on command `claude-desktop`.
   > Author fixed this in d84eed8d. The launcher checks the additional app identity before dispatch.
2. **Minor** `packages/maprisma_core/lib/src/desktop_clients.dart:89`. The Codex entry could resolve to the shared ChatGPT application without checking a deny rule on ChatGPT.
   > Author fixed this in d84eed8d. The check uses the resolved entry, so it leaves standalone Codex and web links independent.

## Round 2 (Antigravity, 2026-12-31, commit d84eed8d)

**CLEAN**. Both fixes and their regression test were reviewed. With a disposable profile the packaged service refused both launches under explicit application rules.

## Reference follow-up (Antigravity, 2026-12-31, commit fd029572)

**CLEAN**. The installed catalog comparison exposed a missing temporary session flag in the development reference. The reference now reports the capability for the bundled Linux CLIs and excludes desktop apps from CLI repair and update actions. All 29 focused Python checks and type checking passed.

## Verification

- Core analysis and 53 focused tests passed. They cover desktop entries, signed data-only add-ons, template metadata, permissions, installation and the temporary local session. Seven synthetic probes exercised the installed Codex CLI and Claude Code in a private network namespace, including interactive terminals and conflicting project settings. No model or account was used to generate answers.
- The author signed two separate desktop add-ons. The two tracked templates matched the signed manifests. Maprisma verified both archives, imported them and enabled them. The signed archives remain local.
- The user requested an external Claude install and a clean ChatGPT install through Maprisma. After the preliminary package check, only the shared ChatGPT desktop package was removed. The Maprisma service detected external Claude, offered ChatGPT and ran the exact reviewed Omarchy install command. A restart detected both applications and the Codex registration. Package verification showed no missing files. The packaged launcher opened a ChatGPT window. No desktop account sign-in or chat was tested.
- A disconnected Linux preview exercised the missing-app list, install preview and cancellation. The private namespace remapped root owners. Local launcher copies with absolute executable paths then exercised the installed chooser and both Details pages. A stopped provider offered no model. The trace showed no install approval, browser launch or agent start. Separate host checks verified the original system launchers.
- The manual HTML is updated in all eight languages. No release or PDF rebuild was performed. Windows verification is pending.
- Type checking and the release transport check passed. The Python suite had one failure in 1,462 checks. The skills fixture assumes only Claude reads the folder. The same check passed in a private namespace with the system Crush and Cursor Agent executables hidden. No personal installations were changed by this retry.
- The full Flutter suite passed 977 tests with one skip. All 69 differential cases passed across the initial run and the rerun after the reference correction.
- The full core suite had 1,243 passes, ten skips and 37 failures. All 24 failures outside the prior baseline passed on focused retries. The remaining 13 match the earlier dictation, plugins, map status and usage failures.
- Next verify the Linux preview natively on CachyOS under Hyprland, KDE Plasma, COSMIC and GNOME. Port applicable changes to Omarchy AI Agents Map after those checks. Hold Windows verification until both steps are complete.
