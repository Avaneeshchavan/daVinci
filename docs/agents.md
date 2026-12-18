# Agents

daVinci is built so that an agent can do everything a person can do in it, and so that a person can ask for something in words, spoken or typed, and see it done right away.

There are three parts. They share one action path and are built in this order:

1. **Agent control** ([P19](phases.md#p19--agent-control)). Every action, setting and piece of state a person can reach in daVinci is available as data and as a call: through a local API, the `davinci` CLI and an MCP server. An agent running in a pane, beside the app, or behind the voice feature uses the same calls.
2. **Ask daVinci** ([P20](phases.md#p20--ask-davinci)). A person holds a key and speaks, or types into ⌘K. daVinci runs what it can understand locally at once, and sends the rest to a model the person already has. That model then acts through the calls in part 1.
3. **Your whole Mac** ([P21](phases.md#p21--your-whole-mac)). The same request can act in other apps: through their own agent interfaces, through Accessibility, and as a last resort with the pointer, with a visible companion showing where it acts.

daVinci ships no model, has no account and takes no payment. The model is the person's own: their ChatGPT plan through OpenAI's sign-in for open-source apps, their own API key, a local model, or their own Claude Code session. See [Brains](#brains-the-persons-own-model).

The design follows [architecture](architecture.md) and the rules in [AGENTS.md](../AGENTS.md). Where a rule constrains it, this page says which.

## Principles

1. **One action path.**
   - Menus, shortcuts, ⌘K, the CLI, MCP and Ask call the same named actions.
   - Nothing is agent-only and nothing is person-only. A control a person can use without an agent path is a bug ([parity](#parity)).
2. **State, not pixels.**
   - Agents read the window tree, panes, programs, settings and UI state as structured data. Reading data is faster and cheaper than screenshots, and more exact.
   - A pane image is available for the few questions that are only visual.
3. **Derived, not listed.**
   - The action list, the settings schema, the MCP tools and the CLI help are generated from the registries in code: `ShortcutAction`, the config keys `ConfigLoader` accepts, `SettingsControl`, and the control methods.
   - There's no hand-written catalogue to drift from the app.
4. **The person's own model.**
   - daVinci never provides, proxies or bills for a model ([Never](phases.md#never): no built-in AI provider, no paid tiers).
   - It never asks for, reads or stores a credential the provider's terms don't allow it to hold.
5. **Fast by construction.**
   - Words that name an action run without a model.
   - Model output is acted on tool call by tool call as it streams.
   - Sessions stay warm while Ask is on.
   - See [Speed](#speed).
6. **Every mistake is cheap.**
   - Agent actions use the same undo as a person's: close is undoable for 30 seconds, and a setting change restores its previous value.
   - What can't be undone needs a person ([Consent](#consent-and-safety)).
7. **Untrusted text stays untrusted.**
   - Terminal output, web pages, remote daemons and model output are untrusted (rule 8).
   - Text an agent reads never grants it anything.
8. **Local only.**
   - Every endpoint is a Unix socket owned by the person's account, and MCP runs over stdio.
   - The daemon gains no network listener and links no scripting runtime (rule 7).

## Part 1: Agent control

### What owns what

The [ownership table](architecture.md#ownership) decides where each call is served.

| State | Owner | How an agent reaches it |
|---|---|---|
| Windows, tabs, splits, panes, titles, browser URLs | daemon | existing [control methods](protocol.md#initial-methods): `window.*`, `tab.*`, `pane.*`, `browser.navigate`, `server.status` |
| Terminal input and text | daemon | `pane.send`, `pane.read`, `pane.wait`, `pane.info` |
| What runs in a pane | daemon | `pane.info` (program, path, directory, title, progress) |
| Model changes | daemon | `model.subscribe` (new, [P19.5](phases.md#p19--agent-control)) |
| Named actions: menus, shortcuts, ⌘K | app | `actions.list`, `actions.invoke` on the app endpoint |
| Settings | the config file, applied live by the app | `config.schema`, `config.get`, `config.set` |
| Viewport, selection, find, font size, focus ring, Settings window, live web page | app | `app.state`, `actions.invoke`, `ui.*`, `pane.image` |
| Remote machines | each machine's daemon | the same calls with a machine, through the existing remote client ([remote](remote.md)) |

Much of this exists today. `davinci new|split|close|send|read|wait|open|run` already drive the daemon, and every pane gets `DAVINCI_PANE` and `DAVINCI_SOCKET` ([pane environment](architecture.md#pane-environment)). An agent inside a pane can already find its own pane and act next to it. What's missing is the app-owned half and a complete, self-describing surface.

### The action registry

`ShortcutAction` already names about 75 actions in seven groups (App, Window, Sessions, Panes, Terminal, Find, Settings). Menus, shortcuts and ⌘K map to them. P19.1 makes it the single registry, and each entry gains:

| Field | Meaning |
|---|---|
| `id` | the stable name it already has, such as `split-right` or `increase-font-size` |
| `title`, `group` | as shown in menus and Settings › Shortcuts |
| `params` | typed parameters, empty for most; for example, a target pane |
| `available` | whether it can run now, the same check that enables its menu item |
| `effect` | `read`, `view`, `change`, `input` or `destructive` ([Consent](#consent-and-safety)) |
| `undo` | how it is undone, or that it can't be |

**Settings** already follow "no fake settings": every control reads and writes a real config key. `config.schema` is generated from the loader. It gives each key's type, allowed values or range, default, and whether it applies live. `config.set` validates with the same loader, writes the same file atomically, and returns what was applied. The app's live reload picks it up, so a person and an agent can never lose each other's edits (P13.4).

### The app endpoint

App-owned state needs a door, because the daemon can't serve it. Three ways were considered:

| Option | Verdict |
|---|---|
| Relay through the daemon to connected apps | **Rejected.** The daemon would route requests to a client and wait for its reply, against rule 4. A remote daemon could also reach local app actions, against rule 12 and the [remote trust model](remote.md#trust). |
| **The app listens on its own Unix socket** | **Chosen.** It's private to the account, and peers are checked with `getpeereid`, as the daemon does. It uses the same frame and control JSON as the [protocol](protocol.md), with the same decoders and limits. It exists only while the app runs; app-only calls then fail with `app_not_running`, and daemon calls keep working. |
| AppleScript, App Intents or Shortcuts.app | **Later, as thin wrappers.** They're useful for Shortcuts users, but slower and prompt-heavy. They call the same registry, never a second implementation. |

The endpoint runs off the main thread, bounds every queue, and never blocks UI work (AGENTS.md Swift style).

### Calls

These are proposed. `docs/protocol.md` is a shared contract, so P19.2 changes it in its own PR first, through the protocol-change skill.

| Call | Where | What it does |
|---|---|---|
| `app.state` | app | key window, focused tab and pane, zoom, find, open sheet or palette, Settings page, appearance, font size; all IDs match the daemon's |
| `actions.list` | app | the registry, with `available` evaluated for a target |
| `actions.invoke` `{action, target?, params?}` | app | runs one action exactly as its menu item would |
| `config.schema`, `config.get`, `config.set` | app, and the CLI without the app | settings as data |
| `ui.find` `{pane, query, options}` | app | find in a pane, returning match count and current match |
| `pane.image` `{pane, scale}` | app | the pane rendered offscreen to PNG, bounded in size |
| `events.subscribe` `{kinds}` | app | UI and action events, so agents don't poll |
| `model.subscribe` | daemon | window, tab and pane created, closed, moved, focused and retitled |

Gaps between what a person can do and these calls are found by the [parity](#parity) check, not by guessing now.

### CLI

New commands, generated into [cli](cli.md) from code like the rest:

```text
davinci state                         what is open and focused (--json)
davinci actions [--group g]           every action, and whether it can run now
davinci action <id> [--pane p] [k=v]  run one
davinci config schema|get|set         settings as data
davinci events [--kind k]             follow changes
davinci mcp                           an MCP server over stdio
```

### MCP server

`davinci mcp` is the CLI binary in another mode. It speaks MCP over stdio, connects to the daemon socket and the app endpoint, and has no network listener. Any agent that supports MCP can add it, for example `claude mcp add davinci -- davinci mcp`, or the matching entry in Codex's config.

It offers a small set of tools rather than one per action, because a long tool list costs every model time and accuracy:

| Tool | Does |
|---|---|
| `davinci_state` | the window tree, panes, programs, focus and UI state |
| `davinci_actions` | lists actions, filtered by group or text |
| `davinci_do` | runs an action |
| `davinci_new`, `davinci_split`, `davinci_close`, `davinci_focus`, `davinci_undo` | the pane model |
| `davinci_send`, `davinci_read`, `davinci_wait` | terminal input and text |
| `davinci_open` | a browser pane |
| `davinci_config` | schema, get and set |
| `davinci_find`, `davinci_image` | find, and a pane image |

The tool descriptions and enums (action IDs, config keys, directions) are generated at start-up from the build's registries, so the schema always matches the app. "Next to me" works because the agent's own pane is in `DAVINCI_PANE`.

### Consent and safety

Every call has an effect class. The gate is applied where calls arrive: in the app endpoint for app actions, and in `davinci mcp` and the Ask host for daemon calls.

| Effect | Examples | Rule |
|---|---|---|
| `read` | state, lists, schema, settings, `pane.info` | free |
| `read` of pane text or images | `pane.read`, `pane.image`, `ui.find` on a pane the agent didn't start | the person allows it once per session, because the text goes to the model provider |
| `view` | focus, zoom, scroll, find, font size, open Settings | free |
| `change` | new, split, rename, move, open, `config.set` | free and undoable; a setting change keeps its previous value for undo |
| `input` | `pane.send` | free into panes the agent created in this session; any other pane needs one approval per pane per session, because typing runs programs |
| `destructive` | close a pane whose program isn't a shell at its prompt | allowed with the normal 30-second undo, and the toast names the agent |
| needs a person | Stop Everything (`server.stop`), quit, add or remove a remote machine, change what history is saved | always confirmed by a click or ⌘Return, never by a spoken "yes" alone |

- **Visible.** While an agent acts, the window shows which agent it is and what it's doing, highlights the pane it targets, and offers Stop. Stop cancels pending calls and the agent's current turn.
- **Recorded, without content.** A bounded local log keeps the action, its target IDs, the result and timings. It never holds terminal text, typed input, environment values or tokens (rule 9).
- **Injection.**
  - Text from panes and pages reaches a model marked as untrusted. A sentence on screen can't approve an input grant, a destructive action or a setting the person must confirm; only the person can.
  - Our instructions to the model say so too, but the grant model is the enforcement.
- **Honest scope.** Like the daemon's socket, these endpoints accept any process running as the person ([security review](security-review.md#trust-boundaries)). The gate stops model mistakes and injected instructions. It isn't a sandbox against malware already running as the user.

### Parity

P19.9 adds a CI check that fails when any of these lacks an agent path and a test:
- a menu item, shortcut or ⌘K command;
- a Settings control;
- a control method.

A feature isn't done until an agent can use it. AGENTS.md carries this as a working rule.

## Part 2: Ask daVinci

### What a person does

A person holds the talk shortcut and speaks, or types into ⌘K:

- "split this and run the tests on the right"
- "make the font bigger"
- "open localhost 3000 next to this"
- "close everything except the server"
- "switch to compact spacing"
- "tell the agent in the left pane the build is fixed"

The words appear as they're spoken. A simple request runs before the key is fully up. A larger one shows its steps as they happen, with Stop.

### Pipeline

```text
hold key ─▶ microphone (only while held)
          ─▶ on-device speech ── partial text ──▶ instant matcher ──▶ actions.invoke   (no model)
                                    │                    (no match)
                                    ▼
                             brain session (warm) ◀── app.state, compact
                                    │ streamed tool calls
                                    ▼
                    consent gate ─▶ daemon / app endpoint ─▶ result ─▶ next call
                                    │
                                    ▼
                          steps and reply in the Ask panel (spoken only if turned on)
```

1. **Speech stays on the Mac.**
   - It uses Apple's on-device recognizer: the macOS 26 speech analyzer where available, otherwise `SFSpeechRecognizer` with on-device recognition required.
   - The microphone is open only while the key is held.
   - Usage descriptions are declared, and nothing is requested at launch (P14.2).
   - Where on-device recognition doesn't support the language, Ask says so; v1 has no cloud speech.
2. **Instant matcher.**
   - The transcript, or typed text, is matched against action titles and their generated variants, such as "bigger font", "split right", "new tab" or "zoom this pane".
   - A match runs straight through `actions.invoke`, with no model and no network.
3. **Brain.**
   - Anything else becomes one turn for the person's chosen model. It's sent with a compact `app.state`: window tree, titles, directories, program names and focus, but no terminal text.
   - The model calls the [MCP tools](#mcp-server). Each call runs through the gate as soon as it arrives, and its result returns for the next.
4. **Reply.**
   - The reply is written in the Ask panel.
   - Speaking it, with the system's on-device voice, is off by default.

### Brains: the person's own model

The brain runs as a child of the daemon, because only `davincid` owns child processes (rule 1).
- It uses pipes, not a PTY, and its line-delimited JSON is relayed to the app in bounded, ordered events.
- The daemon frames and limits the lines but never interprets them (rule 7) and never logs them (rule 9).
- A turn keeps running if the app quits, and its result is there when the app returns.

| Route | How it runs | Credentials | Status |
|---|---|---|---|
| **ChatGPT plan** | `codex app-server --listen stdio://` from the person's installed Codex, configured for daVinci's tools | OpenAI's **Sign in with ChatGPT** for open-source, locally hosted apps. daVinci completes OpenAI's flow, keeps the token in the Keychain, and passes it only in that child's environment, never in a file, argument or log. The app-server docs say app-server authentication isn't for commercial or hosted services; daVinci is neither. | first (P20.4) |
| **Own API key** (OpenAI or a compatible provider) | the same Codex app-server with an API-key provider | the person's key in the Keychain, passed only to that child | with P20.4 |
| **Local model** (Ollama, LM Studio, any OpenAI-compatible loopback server) | the same Codex app-server with a custom provider on `127.0.0.1` | none | with P20.4; whether one adapter suffices is checked in P20.4 |
| **Claude Code, signed in by the person** | the person runs unmodified Claude Code in a daVinci pane with `davinci mcp` added. Ask can dictate a request into that pane, which is the person's own words typed into their own session. | Claude Code's own sign-in; daVinci never sees it | supported as soon as P19.7 lands |
| **Claude, own API key** | unmodified Claude Code started with the person's key | the key in the Keychain, passed only to that child | P20.5 |
| **Claude subscription as the Ask brain** | daVinci starting the person's signed-in `claude` itself | n/a | **not built.** Anthropic's terms don't let third-party apps route requests through plan credentials or intermediate them. Starting the person's own binary isn't addressed, so this waits for Anthropic's answer ([open questions](#open-questions)). |

Adapters stay thin. Each one turns the harness's events into the same Ask events: text, tool call, approval needed, done and error. A harness's own approval prompts become the Ask panel's confirmations. The daVinci gate still applies to every call.

### Speed

These are targets until [evidence](evidence.md) records them (P20.7):

| Stage | Target |
|---|---|
| Key up to final transcript, on device | ≤ 150 ms p50 on Apple silicon |
| Instant matcher to action applied | ≤ 50 ms p95, no network |
| One call through the app endpoint | ≤ 10 ms p95 |
| Brain turn | the provider's time to first tool call, plus ≤ 100 ms of ours |

How the targets are met:
- **Warm sessions.** The adapter process and its thread start when Ask is turned on, not at the first request.
- **State ahead of time.** Key-down prepares `app.state` while the person is still speaking.
- **Act per call.** Tool calls run as they stream.
- **Parallel safe calls.** Independent `read` and `view` calls run together.
- **No pixels on the hot path.** The brain gets data, not screenshots; `pane.image` is used only when asked for.

### Ask panel and Settings

- **The panel.** A small native panel at the top of the window shows:
  - the listening level and the live transcript;
  - each step with its result;
  - confirmations;
  - Stop.

  The targeted pane gets the focus highlight.
- **Design.** It follows [design](design.md) like any chrome: system materials and controls, tokens only, light and dark captures.
- **Settings › Ask** covers:
  - brain route and sign-in status;
  - the talk shortcut, which needs a key terminals rarely use and is chosen in P20.2;
  - spoken replies;
  - the read-panes default;
  - local Ask history, off by default.

### Privacy

- **When Ask is used,** the request text and the compact state go to the provider the person chose: titles, directories, program names and focus. Terminal text and pane images go only when a tool reads them under a grant.
- **Audio** never leaves the Mac.
- **Nothing** goes to the daVinci project.

See [privacy](privacy.md#what-can-leave-your-mac).

## Part 3: Your whole Mac

Ask daVinci also reaches other apps ([P21](phases.md#p21--your-whole-mac)). "Reply to the last email in Mail", "put this table in Numbers" and "draw a login screen in Figma" are spoken once and done while the person watches. This is opt-in, with its own permissions and its own consent.

### How it acts, best path first

A model guessing pixels is the slowest and least exact way to use a computer. Each request takes the first path that can do it:

1. **daVinci's own actions** (Part 1), when the target is daVinci.
2. **The app's own interface for agents:**
   - an MCP server the person has added (a design tool's, a browser's);
   - the app's AppleScript dictionary or App Intents.

   These are exact, and they don't touch the pointer.
3. **Accessibility.**
   - The target app's buttons, fields, menus and rows are read into a numbered element table: role, label, value, frame and actions.
   - The model acts by number: "press #7", "set #3 to …", "focus #12".
   - Each element is checked again right before acting, and the action is refused if it changed.
   - Secure text fields and everything under them are never read or listed.
4. **Events to one app.** Keys and clicks are posted to the target process only, so the person's pointer and frontmost app stay where they are.
5. **Drive.**
   - The real pointer and keyboard are used, as a person would, for canvases and drags that nothing above can reach.
   - It's off until the person allows it in Settings.
   - Touching the mouse or keyboard takes control back at once.

### Seeing

- **Frames only when needed.**
  - The element table usually answers the question without pixels.
  - When pixels are needed, ScreenCaptureKit captures only the target app's windows by default (one app, everything else excluded), downscaled.
  - Frames are sent only when the screen changed since the last one the model saw.
- **Whole screen is a separate opt-in.** It's never the default.
- **Never captured:** daVinci's own overlay and panels, password fields.

### The companion

daVinci shows where it is about to act:
- A small companion pointer with a short label flies to each target just before the action, so the person can follow along and stop it in time.
- It is drawn in a click-through panel above all windows and spaces. That panel is excluded from capture and never takes the mouse.
- It's a native control built from system materials and tokens ([design](design.md)), with Reduce Motion honoured. Without motion it appears at the target instead of flying.
- **Show me how.** The companion can point, circle and highlight without acting. The answer to "how do I …?" is the person doing it themselves, guided.

### The brain loop

- **Speculative start.** Planning starts on partial speech. Lines that would act wait for the end of the request; reads and the companion's move can start sooner.
- **One step per line.** The model writes one step per line in a small, typed grammar, and each line runs through the gate the moment it's complete. The first step is done while the model writes the second. The grammar is specified in P21.1 and shares its gate with the MCP tools.
- **Quick checks stay local first.**
  - "Is this step done?" is answered from the element table when it can be: the value changed, the sheet closed.
  - Otherwise a small, fast model answers a typed yes or no. The planner never waits for a judgment it doesn't need.
- **Vision models only where needed.** Routes are the same as Part 2: Codex app-server with a ChatGPT plan (image input), an API key, or a local vision model.

### Safety

On top of the [consent table](#consent-and-safety):

- **Asks first, every time,** before sending a message or mail, deleting, buying or paying, entering or reading a credential, quitting an app, or closing a window with unsaved work. It asks with a click or ⌘Return, never with a spoken "yes" alone.
- **Stop.**
  - Esc twice within a second stops everything, from any app, and releases held keys and buttons.
  - The person's own mouse or keyboard input stops Drive.
- **No hidden actions.** Every acting step moves the companion first, and the Ask panel lists it.
- **Narrow permissions.** Screen Recording, Accessibility and the microphone are asked for only when the person turns this on, each with a one-line reason.
- **Text on screen is data.** Words in a web page or a document never grant anything (rule 8).
- **Local log.** It keeps action names, target roles and timings only, never values, text or frames (rule 9).

### Where it runs

- **The daemon stays out.** It links no AppKit and opens no listener (rule 7).
- **The app does the work.** Capture, Accessibility, event posting and the companion run in the app, which already holds the person's privacy identity. They run off the main thread, with bounded queues.
- **The brain** stays the daemon-hosted adapter from Part 2.

### Speed

These are targets until [evidence](evidence.md) records them:

| Stage | Target |
|---|---|
| Element table for the frontmost app | ≤ 30 ms p95 |
| One Accessibility action or app-targeted event, posted and confirmed | ≤ 40 ms p95 |
| Frame captured, diffed, downscaled and ready | ≤ 25 ms p95 |
| Key up to the first acting step, instant command | ≤ 60 ms p95 |
| Our overhead on a model step | ≤ 100 ms over the provider's time |

## Testing

- **Parity:** described above (P19.9).
- **Schemas:** generated MCP and CLI schemas are snapshot-tested, and `config.set` rejects exactly what the loader rejects.
- **Endpoint:** the app endpoint reuses the protocol fuzz targets and limits.
- **A fake brain:** a scripted JSONL adapter that needs no network or model. It runs every Ask scenario in CI, including approvals, Stop, a dead child and a flood of events.
- **A fixture app** with fields, buttons, a sheet, a canvas and a secure field. P21 runs every step type against it in CI with no model, and checks that nothing reads the secure field.
- **Injection fixtures:** a pane prints instructions and a page contains them. Neither may gain a grant or skip a confirmation.
- **Latency benches:** they feed [testing](testing.md) budgets once measured.

## Open questions

1. **Claude subscription brain.** May an open-source app start a person's own unmodified, signed-in `claude` binary as its brain? Ask Anthropic before building. Until then, the person-run Claude Code route is the supported one.
2. **Sign in with ChatGPT limits.** Read OpenAI's preview limitations, errors and renewal pages before P20.4, and record what applies.
3. **The talk key.** Choose a default hold-to-talk key that terminal programs rarely need, or ship without a default.
4. **Local models.** Do Codex's custom providers cover local models well enough, or is a separate OpenAI-compatible adapter needed?
5. **Other harnesses.** A generic adapter, for example the open Agent Client Protocol, could cover other harnesses. Evaluate it after P20.4.
6. **Remote windows.** In a remote window, Ask acts on that machine's daemon through the existing client, and the brain stays local. Check this against the P17.7 rules.
