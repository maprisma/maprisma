# Windows self-update review

Antigravity reviewed the Windows updater wiring, installation checks, versions, and user manuals on 2027-01-02. It identified a gap in the installer workflow. Installing the same build twice would pass even if the second run kept stale version metadata.

The workflow now writes a different version to the installed metadata between passes and verifies the repaired version with the Dart updater. The installer builder also rejects mismatched bundle versions. The app checks for active work before updating and follows its normal shutdown path without hiding to the tray.

The follow-up review was **CLEAN**.
