# 124 • Windows tests without Unix permission tools

Resolve the seven stock-shell failures returned on handoff 31. Guard only the five unconditional chmod calls in the add-on hints, dictation, map chain, provider configuration and router child fixtures. Keep all test assertions, Unix permission setup and application code unchanged. Verify with a Windows PATH without chmod, run the Linux checks and audit the preview bundle. No UI, protocol, version or release changes.
