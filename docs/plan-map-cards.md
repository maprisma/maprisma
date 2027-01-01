# Maprisma • Map cards and navigation

Design proposal for the Flutter AI Map on Linux and Windows. No changes to the running app.

## What should happen

Select **Details** on a server to find out what you can ask it to do, what content it covers, and which agents can use it. Select **More…** for operations. On a long map, use the sort button on the Agents or Models header to bring connected and installed items to the top without losing the order you made by hand.

### Group headers

```text
Agents                    [sort] [puzzle]     Models                   [sort] [+]
4 on · 3 more available                       8 local
```

Replace the generic Expand glyph in MapGroupCard. Keep the header click as a shortcut to the same category page. Give each icon an independent focus target. Clicking sort must never open the page.

* **Puzzle piece** on Agents and Providers opens the existing category view with the enabled and available add-ons and their switches. Use “Activate or manage agent add-ons” and “Activate or manage provider add-ons”. Keep availability checks and running-agent locks. Opening the list never enables anything.
* **Plus** on Models or MCP servers and skills opens the appropriate add choices. Use “Add a model” or “Add an MCP server or skill”. Keep the header body for browsing the category. These columns have no matching add-on switches.
* **Sort** opens a checked menu with Manual order (default) and Installed & connected first. Show the selected mode in the tooltip and accessible name. Mark the active sort with a check. Make the tooltip available on hover and keyboard focus, dismissible with Escape. Keep the icon visible at minimum width. Let long titles wrap or shorten before shrinking targets.
* Keep controls reachable on tall lists. As a follow-up, try docking the same controls under the tabs once the header scrolls out of view. Avoid duplicate keyboard stops.

### Order without losing positions

Use one saved preference per column. Apply it **inside each group**, preserving Local, Online, provider and folder boundaries. For example, an installed idle agent, a connected agent and an install suggestion become connected → installed idle → suggestion. Reverting to Manual restores their exact order.

1. Connected and present, including a selected remote model if available.
2. Other installed agents, configured services and models verified on disk.
3. Catalog offers and install suggestions. Keep missing references visibly marked for repair with their lines intact. Keep Add and +N more rows at the end.

Use real configured links and selected models. An offer, a listing in a provider folder, a pin, recent activation or an activity animation alone does not establish a connection. A remote model should never receive an Installed label based on provider login. Reuse the existing chosen-provider-model exception for serves edges. Preserve pin visibility and the independent Used only filter.

Stable-partition the manual list, retaining source order for new entries. Save the preference separately from order and card_order. Defer moves during hover, keyboard interaction, menu use and drag. Keep focus on the same ID after refresh. In sorted mode offer “Switch to manual order to rearrange” on a reorder attempt. Check that connected models survive the core's modelsShown limit before sorting. On the focused list, sort equivalent items using the same preference.

### Details and More…

The editor already sends different events. In flutter_app/lib/main.dart, _nodeMenu looks for an add-on by bare ID and falls back to _aiNode, which also handles Details. Branch by node kind **before** the add-on lookup. Share this behavior with the focused category list. Keep unrelated agent and provider menus intact.

**Details** opens a read-only inspector. Reuse ItemDetailsView from Discover. Keep one inspector outside the scaled canvas, on the right when there is room and in the current overlay on narrow windows. Show the selected name and purpose first. Put configuration and generic setup under disclosure controls. Switching items replaces the content. Reject late replies using the request generation and full node identity. Preserve focus and pan when closing.

| Item | First view | Expand on demand |
| --- | --- | --- |
| MCP server | Exact variant, documented purpose, example capabilities from cached tool descriptions, configured agents, last check | Searchable tools and parameters, cached prompts, known resource scope, transport, sanitized settings |
| Skills folder | Folder, number of skills, configured agents, summed instruction size and coverage | Select a member by relative path, including when names repeat |
| Individual skill | Description, when to use it, instruction file size | Declared requirements, scripts, reference files and assets with counts and separate sizes |

Illustrative server copy — “Searches issue titles and reads issue threads. 7 cached tools · 2 configured agents. Repository scope unknown.” Illustrative skill copy — “Extracts tables from PDF reports. 4.2 KiB instructions · 2 scripts · 3 references.” Use documented facts. Avoid guessing permissions or claiming that all content is indexed.

Read bounded local metadata on demand. Report measured bytes with units. For a partial scan show the file count measured and label the subtotal. Never follow links outside the skill root for sizing. Keep instruction bytes, total folder bytes and runtime context usage distinct. For a remote server show cached description size only if useful. Remote data size stays unknown unless explicitly supplied. Distinguish unchecked, failed, partial, stale and confirmed empty. The current tool cache does not inventory resources. Never infer scope from the tool count or start a server when opening Details. Omit raw arguments, credentials and sensitive URLs.

**More…** offers only applicable management actions such as Manage access (preselect this exact item in Discover), Check tools with the existing warning for MCP, or update where supported. Keep existing previews. Omit duplicate first-level commands. Hide More if empty. A missing item should provide a clear unavailable message.

### Layout and dynamic cards

* Add 8 logical pixels outside the transform below the control strip for roughly 16 at normal zoom. Keep header hit testing, resize handles and Smart Cards aligned.
* Keep existing responsive columns and saved widths. Trial a 144 logical pixel maximum automatic inter-column gap on wide windows, with 36 minimum. Split surplus evenly at the sides. Measure the actual visible header and card bounds, excluding hidden columns, scroll slack and the synthetic minimum canvas height.
* Fit to available width on entry and Ctrl+0. Center each axis that fits. Start tall maps at the top so the headers stay reachable. Keep ordinary wheel scrolling and the 30–200% zoom limits.
* For +/− and shortcuts, take the usable viewport center c, excluding the inspector. Obtain p = controller.toScene(c) before zoom. Set translation to c − newScale × p. Then center fitting axes and clamp overflowing axes. Apply the same rule after resize. Remove zoom-dependent layout inset compensation when the transform handles centering. Keep saved node positions unchanged. Consider pointer-anchored Ctrl+wheel later.
* Keep card bounds and line endpoints stable. At overview show name, connection state and count. At normal zoom add scope or status. At close zoom add a short capability preview in reserved space. Try transitions around 75% and 120% with a small dead band to avoid flicker. Keep all actions available by keyboard at every level. Keep full text in the inspector.

## Delivery sequence and acceptance

1. **Separate commands.** Test map_editor.dart, main.dart and map_addons_focus.dart with both node kinds, same-name add-ons, server variants and no available action. Opening Details must never run a tool. Ensure Discover still shows the correct item.
2. **Header controls and sort.** Update map_groups.dart, map_layout.dart and the layout validator in packages/maprisma_core/lib/src/settings.dart. Check map_graph.dart for early truncation. Test restarts, ties, hidden columns, disconnected pins, missing models, focus, locks and restoring manual order.
3. **Richer data.** Start from core.dart itemDetails and mcp_tools.dart. For new fields update packages/maprisma_core/protocol/routes.json first, regenerate protocol docs and client, then implement the core and Flutter view. Test duplicate skill names, inaccessible folders, stale caches, redaction and selection races.
4. **Viewport and dynamic cards.** Change map_editor.dart, map_layout.dart and map_zoom.dart together. Verify the fallback board in agent_map.dart. Exercise 2–4 columns, saved widths, tall lists, drawer open, 3D styling and repeated zoom cycles after pan. Target equal fitting margins within 1 logical pixel and at most 1 pixel of round-trip drift when unclamped. Verify drag targets and links at 30%, 100% and 200%.
5. **Release checks.** Localize in all eight languages, update the manual, run focused checks and AgY review, then final suites and Linux/Windows checks at multiple DPI settings. Compare map benchmark results with the existing baseline before enabling dynamic content broadly.

## Research behind the choices

* [MCP tools](https://modelcontextprotocol.io/specification/latest/server/tools) and [resources](https://modelcontextprotocol.io/specification/latest/server/resources) use separate discovery operations. Show their coverage separately.
* [Agent Skills specification](https://agentskills.io/specification) separates initial metadata, instructions and on-demand files. Use those same distinctions in the size display.
* [React Flow contextual zoom](https://reactflow.dev/examples/interaction/contextual-zoom) and [fitBounds](https://reactflow.dev/api-reference/types/react-flow-instance) illustrate changing content with zoom and fitting padded bounds. Use the interaction ideas in Flutter.
* [D3 zoom](https://d3js.org/d3-zoom) and [Flutter toScene](https://api.flutter.dev/flutter/widgets/TransformationController/toScene.html) inform the focal-point calculation.
* [W3C tooltip pattern](https://www.w3.org/WAI/ARIA/apg/patterns/tooltip/) covers focus and hover. [Dart List.sort](https://api.dart.dev/dart-core/List/sort.html) explains why ties need explicit ordering.
