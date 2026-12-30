# Goal-based tuning review

## Round 1 (Antigravity, 2026-12-30, e851e00f)

1. **High** `packages/maprisma_core/lib/src/llama_tune.dart:491` A guided run that fit fewer than 16,384 tokens could skip a valid measurement and replace an earlier record with a skip reason.
   > Fixed in 363cdffc. The guided minimum was removed. A small supported window remains measurable.
2. **High** `packages/maprisma_core/lib/src/llama_tune.dart:479` Extra workload headroom could become a saved cap for all later goals.
   > Fixed in 363cdffc. Workload choices influence processing, and the saved capacity no longer has a workload cap. Benchmark previews preserve larger and automatic configured windows.

## Round 2 (Antigravity, 2026-12-30, 363cdffc with GUI draft)

1. **High** `packages/maprisma_core/lib/src/provider_config.dart:630` Missing model metadata let a placement target reduce a valid 65,536-token measurement to 16,384.
   > Use measured capacity when the cache cannot be calculated. Clamp to a known trained limit. Added a regression covering three goals.
2. **High, investigated** `flutter_app/lib/provider_config_view.dart:68` The reviewer suspected that an inherited explicit default could appear unset and bypass confirmation.
   > The file reader merges the explicit default before the model in `provider_config_files.dart:133`. Its configured-key list includes inherited keys. Added an end-to-end file-reader regression to verify this behavior.
3. **Minor** `flutter_app/lib/provider_config_view.dart:240` The shorter-window checkbox could appear for a larger manual value.
   > Record approval only for a reduction.
4. **Minor** `flutter_app/lib/main.dart:2796` The loading and review titles still used the previous action name.
   > Both now match the provider button.

## Usability pass (Antigravity, 2026-12-30, working tree after 363cdffc)

1. **High** `flutter_app/lib/provider_config_view.dart:881` Missing model data looked like zero memory use. The draft could offer ungrounded settings.
   > Hide the bar, show unknown memory and withhold automatic drafts without an estimate. Avoid claiming all layers fit when size or layer count is unknown.
2. **Medium** `flutter_app/lib/provider_config_view.dart:326` and `flutter_app/lib/map_smart_card.dart:204` Goal descriptions implied batch controls on providers that lack them. Examples named providers the user might not have.
   > Explain equivalent choices, show launch guidance for Strata and make all three examples provider-neutral. Keep sustained physical batches small even when a prior measurement favored a larger batch.
3. **Medium** `flutter_app/lib/provider_config_view.dart:465` A disabled Apply button required finding a hidden confirmation.
   > Show current and draft context together and link directly to the checkbox in Advanced.

## Round 3 (Antigravity, 2026-12-30, full working diff against ff007fc3)

CLEAN. Read-only review covered diagnostics, the provider controls, measurement handling, inherited contexts and consent, Ask AI, the protocol, generated client and tests.

## Validation

- The final full core run passed 1,071 tests with seven skips. The full Flutter run passed 875 tests with one skip. Changed widget suites ran again after the usability pass. Flutter analysis reported only existing Material import deprecations. Core analysis and formatting passed.
- The Python suite passed 1,462 tests. Type checking, 69 differential cases, compiled transport, protocol, translation and packaging checks passed. The isolated Linux release-mode preview passed its bundle audit.
- Read-only local inventory found 15 sized llama.cpp combinations with no validation blocks. Ollama lacked sizing data and Strata only offered launch advice. Ask AI tests used controlled responses. No live model load or production configuration change was needed.
- The eight manuals were rendered with the project Chromium renderer. With pdfcraft unavailable, PyMuPDF finished the metadata, bookmarks and page labels. The generated PDFs have 126 bookmarks each. All new sections and translations passed the checks. The manual checker still reports drift in nine unrelated sections.
