# Maprisma desktop · AI Helper and project prompts

Proposal for Linux and Windows · 30 December 2026 · baseline `db01988f` · [Review and source evidence](reviews/108-ai-helper-usability.md)

## Decision

Keep **AI Map** and **Projects** as the two main places to work. Give each a clear purpose. The map shows what is installed and how it connects. Projects turns a goal into a plan and approved work. **Ask AI** answers questions about the setup from either place. **Settings → AI Helper** explains which AI answers, what it can receive and how to change it.

The most useful first change is to let people ask a question without losing their place or their text. The next is to let them save a good project goal and use it again. Offer a simple starting point and faster keyboard access in the same interface. Avoid a permanent beginner/expert switch.

## Three journeys to design around

| Person and intent | Proposed path | Success looks like |
| --- | --- | --- |
| First visit, no tools yet | AI Map → Set up my first AI → review available choices → return to the original question | The user can explain what will run, where the question goes and whether it can cost money. |
| Existing setup, new to Maprisma | Find my AI tools → see what was found → select an agent → Show connections or Ask about this agent | The user can follow one connection without reading the whole map or installing a duplicate. |
| Returning project owner | Projects → New project → Use prompt → Review a change → edit the goal → Save project | The user starts from a familiar brief, chooses the folder and team deliberately, and retains control of planning and execution. |

## 1 · First visit and everyday navigation

The [welcome banner](../flutter_app/lib/map_welcome.dart#L118) currently leads with disks and shared model folders. On short windows the details move behind a button. Start with **What would you like to do?** Offer **Find my AI tools**, **Set up my first AI**, and **Explore the map**. Explain the local scan and its limits beside the scan button. Keep the disk advice under **Tools on another drive?** and show it before scanning when needed. Use the existing readiness checks to point to one useful next step. Respect Skip, the [saved tab](../flutter_app/lib/main_tabs.dart#L22) and returning users' layout.

Teach one map interaction on demand. Selecting an agent should make its connected tools and model easy to follow, with a text summary and a keyboard path to the same connection review as dragging a line. Keep the full graph, filters, pins and zoom available. Temporary highlighting must restore the previous view. Let a person dismiss the hint permanently.

On the project board, lead each card with the next decision, such as **Review plan** or **Review permission**. Retain the existing status filters and phase view. In a project keep Goal, Plan, Team, Activity and Setup accessible. Give the primary action visual priority according to the actual state. Show Save for unsaved changes, Review plan when ready for a decision, Run after approval and Pause during work. Keep permission requests and Stop/Pause visible during execution. Move Delete and less frequent actions into a labelled menu. Keep the current confirmations, especially for skipping planning.

## 2 · AI Helper settings and Ask AI

### Proposed Settings → AI Helper

    AI Helper                                      [Check availability]
    See which AI each feature uses.

    Ask AI              Local server · Ollama           [Change]
                        This server may forward requests.
    Reports             Choose when creating a report   [Open Reports]
    Daily AI checks     Off                             [Configure]
    Project teams       Chosen in each project          [How it works]

    [Set up a local model]   [Review permissions]   [Dictation settings]

Illustrative values only. Read the actual feature state, distinguish unavailable from off, and show inherited choices where applicable. Open this same page from Ask AI. Preserve old settings search terms and links. Start with an overview and direct links to existing controls. Avoid creating a second copy of preferences. A status check should identify what it checks before contacting any service. Never make a paid test request on opening the page.

Use **Local server** for a loopback endpoint and retain the forwarding warning. Show **Online · uses plan or tokens** for an online destination. If the saved choice is missing, show its name and **Retry** or **Choose another helper**. Require a deliberate selection before switching destination. Keep the existing consent for previous exchanges, dictation and report data.

### Proposed Ask AI window

    Ask AI                                    [Ollama · Local server ▾]
    Ask about your AI setup.                  [Helper settings]
    This server may forward your question.

    [Which model will run well on this computer?              ] [Ask]
    [Find a model]  [Fix a connection]  [Check sign-in]
    [Saved questions]   [Save question]                  [Options ▾]

Retain the [current unified field](../flutter_app/lib/map_smart_card.dart#L2594), voice input, follow-ups and proposal review. Keep Enter to ask and Ctrl+Enter for a new line. Show the shortcut in a tooltip. Use a text button at normal widths and an accessible compact equivalent when space is tight. Keep the field editable while availability is checked.

| State | What appears next to the question |
| --- | --- |
| No helper configured | “Choose an AI to answer this question.” **Set up helper** opens setup and returns to the intact draft. |
| Check failed | “Maprisma couldn't check your helpers.” **Retry** and **Helper settings**. Keep the draft and avoid claiming nothing is installed. |
| Ready | Show the selected helper, destination, relevant cost and forwarding information. Keep web research in Options with an explanation when unavailable. Make active web use visible before sending. |
| Answer received | Lead with the answer, then the evidence, sources and one applicable review action. Keep Follow up and New question distinct. |
| A change is proposed | Name the affected item, show the existing preview and require explicit approval. Back returns to the proposal or draft. |

Open Ask AI over the current view. Asking from Projects still concerns the AI setup. It does not silently attach a goal, folder, file or conversation. Preserve the active project, subtab, filters, scroll position, focus and unsaved draft. Only an explicit **Show on AI Map** or an action that requires the map should trigger existing departure checks. If an overlay cannot safely coexist with a permission request, give that request priority and retain the question.

## 3 · Prompt management inside Projects

Place **Use prompt** and **Save as prompt** next to **Project goal**. Add **Manage prompts** to the picker and a shortcut from the board's New project menu. A blank goal remains immediately editable. The picker can work before any AI is configured.

    Project goal                                [Use prompt] [Save as prompt]
    ┌─────────────────────────────────────────────────────────────────────┐
    │ Find why the app starts slowly. Measure first and propose a fix.    │
    └─────────────────────────────────────────────────────────────────────┘

    Use prompt                                         [Search by name or text]
    Pinned · My prompts · Examples
    Review a change         Review the changes in [area]. List risks, missing
    Investigate a bug       tests and a short verification plan. Wait for
    Plan a feature          approval before making changes.
    Prepare a release                            [Cancel] [Insert into goal]

Start with four editable examples and plain-language titles. For a first version the bracketed text is an editable cue. Later, optional fields can collect details before insertion. Instructions written inside a prompt do not enforce permissions. Actual access comes from the existing project controls.

- **Choose.** Show a preview, allow search by title and body, and support arrow keys, Enter to insert and Esc to dismiss. With an existing draft, default to insertion at the cursor. Offer explicit Replace with Undo. Preserve line breaks. Never submit automatically.
- **Save.** Ask for a title, show the exact reusable text and default to a personal local copy. Save only text deliberately selected or confirmed by the user. Exclude project metadata, permissions, model configuration, logs and previous replies. Warn users to remove sensitive details. Confirm success after the write completes. Keep the draft if saving fails.
- **Manage.** Allow rename, edit, duplicate, pin and delete with undo. Editing a template leaves existing goals unchanged. A built-in example can be copied into My prompts. A future **This project** scope should remain private to that project unless explicitly exported.
- **Protect work.** For a goal with approval or a paused checkpoint, default to **Start a new draft**. Explain that saving a changed goal can invalidate approval and reset progress. Respect editing locks. Inserting a prompt must never change a team, start an agent, grant permissions or send a message.

Use the same picker design for **Saved questions** in Ask AI, with separate content for setup questions and project goals. Present personal entries first. Keep legacy suggestion order, customizations and reset behavior. The [existing suggestion format](../flutter_app/lib/map_smart_card.dart#L2282) flattens lines and caps entries per group. Project goals need their own multiline storage. Preserve the [2,000-character question limit](../flutter_app/lib/map_smart_card.dart#L2618) and the [16 KiB UTF-8 project goal limit](../packages/maprisma_core/lib/src/features/ai_project_center.dart#L2212). Validate the final combined text before inserting. Never truncate silently.

### Make team setup understandable

Replace **Setup helper** with **Who should suggest the team?** and **Agent profile** with **Who does this work?** Retain the technical names in help. Show “This AI suggests a team. You review it before anyone starts.” Label the phase **Planning** or **Execution** beside the proposal. Replace the tool-heavy example with “Suggest a team to review this change and test it on Windows and Linux.”

If unsaved changes block **Use proposed team**, explain why next to it and offer **Save changes**. Recheck that the proposal is current afterwards. Keep approving the team and running the project separate. Retain direct manual team editing for experienced users.

## What to borrow from other products

| Reference | Useful interaction | Maprisma decision |
| --- | --- | --- |
| [VS Code prompt files](https://code.visualstudio.com/learn/customizations/6-prompt-files) | Workspace and personal scopes, named shortcuts for repeat tasks | Start with personal saves. Add project scope and a keyboard picker after testing. A shortcut inserts editable text. |
| [Open WebUI prompts](https://docs.openwebui.com/features/prompts/) | Named variables can become a short form | Later offer fields such as Area and Expected result. No automatic clipboard, file or environment expansion. |
| [GNOME placeholder pages](https://developer.gnome.org/hig/patterns/feedback/placeholders.html) | Explain an empty state and offer an action | Put Set up helper beside the empty state. Offer a usable first goal in an empty project. |
| [Windows Expander](https://learn.microsoft.com/en-us/windows/apps/design/controls/expander) | Keep secondary controls behind a descriptive header | Collapse optional research and diagnostics. Keep costs, permissions and blocking errors visible. |
| [GNOME keyboard guidance](https://developer.gnome.org/hig/guidelines/keyboard.html) | Logical focus order and shortcuts for common operations | Test the full path without a mouse. Return focus to the insertion point and avoid global shortcuts that intercept terminal input. |

## Delivery and release checks

| Order | Work | Ready when |
| --- | --- | --- |
| 1 · Protect work | Fix draft replacement, improve save feedback and helper recovery, explain blocked team actions and clarify local versus online. | Existing drafts survive selection, cancellation, unavailable helpers and failed saves. Choosing a sample makes zero AI calls. |
| 2 · Simplify navigation | Prototype the welcome choices, AI Helper overview and Ask AI over Projects. Reduce competing project actions. | A question can be asked and closed without changing tabs, dropping a draft or sending project data. Real map changes still pass through existing guards. |
| 3 · Deliver project prompts | Ship local personal prompts, four starters, search, pins, preview, insert, edit and undo. Reuse the picker for existing saved questions. | Multiline text survives restart, switching projects, Unicode limits and concurrent edits. Editing a template cannot change a saved project. |
| 4 · Extend only after testing | Evaluate project-specific collections, optional form fields, keyboard shortcuts and project message templates. | Users repeatedly need the feature. Any message template preserves the difference between queueing and interrupting a running agent. |

**Implementation boundaries.** Use Flutter and the Dart core. Respect the [feature plugin boundaries](plan-feature-plugins.md). The host owns view state and shared picker presentation. Keep project storage and revisions in the Project Center module. Keep legacy Ask AI suggestions readable through existing settings. Define any new list, read, save and delete operations in the protocol before implementation, use opaque IDs, validate ownership, handle stale edits and write atomically. No automatic imports from a repository or cloud synchronization. Do not copy prompts into diagnostics or activity logs. Update the manual and all eight languages. Verify both operating systems before a release.

**Usability test before rollout.** Recruit five first-time users and five experienced users. Observe without coaching. Record completion, time, wrong turns and whether the user correctly names the recipient. Use sample data and avoid recording prompt contents. These are proposed targets, not measured outcomes.

1. At least four of five newcomers find the setup action and ask a first question in under two minutes, excluding installation, sign-in and model download time.
2. At least four of five newcomers can explain who proposes a team, who executes it and when work begins.
3. At least four of five experienced users find and insert a saved goal in under 15 seconds from the goal field, using only the keyboard.
4. Every participant can cancel without starting work. No lost drafts, unintended sends, approvals or silent online switches.

**Engineering checks.** Exercise fresh and upgraded profiles, legacy customized suggestions, offline and slow helper discovery, failed writes, a changed proposal, approved and paused projects, and a pending permission request. Verify keyboard focus, screen-reader labels, light/dark and transparent themes, 855 × 465, 960 × 640 and wide windows, and Windows scaling at 125–200%. Check long translated strings and multiline input. Run the existing widget and protocol tests plus targeted regressions for each journey.
