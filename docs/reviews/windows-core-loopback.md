# Windows core portability review

Antigravity reviewed the Windows listener ownership and established-peer checks.
The first review raised the handling of an unavailable IPv6 socket table. The bridge now distinguishes an unavailable address family from a failed lookup. A follow-up raised the unconditional numeric UID lookup in packages/maprisma_core/lib/src/local_server.dart:290. The Windows path now uses the native SID check directly. Antigravity marked the two-file follow-up CLEAN.

The Windows x64 build and the local helper tests passed. A server started under a different standard user was refused before connection. The complete Windows core suite still has failures.
