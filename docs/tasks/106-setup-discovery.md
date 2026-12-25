# 106 First-run discovery on Windows

## Goal
Show installed agents and providers on the first launch, preserving explicit opt-outs.

## Routes
No contract changes. Use setup.detect and addons.enable_found.

## UI
Show a dismissible progress panel after 700 ms. Keep agent selection available
and omit the signer notice during setup.

## Acceptance
Launch the packaged Windows app with an empty profile and installed command-line
agents. Verify the matched signed add-ons persist without user input. Check that
a disabled agent stays off on restart. Exercise the delayed panel in a widget test.
