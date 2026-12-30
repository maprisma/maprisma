# Maprisma desktop usability review

## Round 1 (Antigravity CLI, 2026-12-30, db01988f)

Read-only design review. The proposed changes are tracked in the [delivery plan](../plan-ai-helper-usability.md). Severity reflects the potential impact on a user. This was an expert inspection, with no user study or production telemetry.

1. **High · Leaving a project to ask a question.** [main.dart, 4036](../../flutter_app/lib/main.dart#L4036) and [695](../../flutter_app/lib/main.dart#L695) put a user through the departure checks and save AI Map as the current tab. Someone asking a quick question may have to decide what to do with unsaved edits and then find their place again.
   > Keep a temporary question over the originating view. Use the existing departure checks for a real navigation. Project data stays out of the question by default.
2. **High · Helper destination and recovery.** [map_smart_card.dart, 1814](../../flutter_app/lib/map_smart_card.dart#L1814) displays a cost label for online helpers. For a local server the header relies on the helper name. The setup action in the [footer](../../flutter_app/lib/map_smart_card.dart#L1919) is separated from the [empty state](../../flutter_app/lib/map_smart_card.dart#L2666).
   > Name the endpoint and keep the existing [forwarding warning](../../flutter_app/lib/map_smart_card.dart#L671). A local server can forward requests. Put the appropriate repair action beside the reason.
3. **Medium · Two people appear to do the same job.** [Project Setup](../../flutter_app/lib/ai_project_center.dart#L1934) explains the distinction in a collapsed hint. [Team](../../flutter_app/lib/ai_project_center.dart#L2313) assigns the actual agents. [Use proposed team](../../flutter_app/lib/ai_project_center.dart#L2059) can be disabled by pending edits without an adjacent explanation.
   > Label each choice by its job. Explain the blocker, save edits separately, revalidate the proposal and keep a distinct review step.
4. **Medium · Finding a saved question.** [Saving](../../flutter_app/lib/map_smart_card.dart#L2282) writes to the general group. [My suggestions](../../flutter_app/lib/map_smart_card.dart#L2720) mixes saved and built-in entries in a wrapping layout. Save feedback appears below the web option.
   > Show saved items first, provide search and pinning, and confirm beside Save once persistence succeeds.
5. **Medium · Helper settings are scattered.** [AI help](../../flutter_app/lib/settings_view.dart#L1257) is in Agents, [rules](../../flutter_app/lib/settings_view.dart#L1017) are in General and [Dictation](../../flutter_app/lib/settings_view.dart#L1554) has its own section. The [section list](../../flutter_app/lib/settings_view.dart#L1585) has no AI Helper destination.
   > Add a summary with links to the existing settings. Keep the individual feature choices and consent checks intact.

## Additional observations from the current widgets

- A temporary Flutter test with a fake client entered “Keep this draft” and selected “Why are answers slow on this PC?” The field contained only the example afterwards. [The selection handler](../../flutter_app/lib/map_smart_card.dart#L2356) replaces the text. Offer Insert and explicit Replace with Undo.
- At 960 × 640 the first expanded suggestions fill the remaining visible dialog. In an 1100 × 850 standalone project fixture, Delete project wrapped onto a separate row below the other actions. The [desktop footer](../../flutter_app/lib/ai_project_center.dart#L3617) gives several actions equal visual weight.
- These renders used test data and a test theme. Native Windows behavior, assistive technology and scaled layouts need separate verification. No application changes were made in this review.

## Implementation review · Antigravity

Read-only review of the changes against the design baseline. The broad review timed out, so the review was split by area.

### Round 1

1. **High · Stale navigation after cancelled setup.** `flutter_app/lib/main.dart:3950` set the return flag before the guide accepted navigation. Cancelling or opening setup during a busy operation could reopen a question on a later trip through the guide.
   > Fixed in `_openGuide` at line 4870. Set the return flag only after the guards pass and do not reopen during departure.
2. **Medium · Two different default helpers.** `flutter_app/lib/map_smart_card.dart:661` remembered a missing helper while `flutter_app/lib/settings_view.dart:593` showed the next available helper as ready.
   > Fixed in `flutter_app/lib/main.dart:7715`. Share the session choice with Settings and clear it on an explicit change.

Core and protocol review CLEAN. Project editor, board and shared picker review CLEAN.

### Round 2

Ask AI, navigation, welcome and settings follow-up CLEAN. The reviewer checked cancellation, draft protection, helper selection and lifecycle handling. Native Windows and participant testing remain separate checks.
