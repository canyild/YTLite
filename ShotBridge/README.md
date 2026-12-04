# ShotBridge

Take a screenshot on your iPhone, mark the parts you mean, draw on it, say what you want, and send it **straight into a Claude Code project** on your computer. Claude gets the image, the numbered areas with exact pixel coordinates, and your notes, then changes the code.

```
 iPhone                               Your computer
┌──────────────────────┐   Wi-Fi /   ┌───────────────────────────┐        ┌──────────────┐
│ Screenshot           │  Tailscale  │ shotbridge serve          │ files  │ Claude Code  │
│  → mark areas [1][2] │ ──────────▶ │  (HTTP + Bonjour + token) │ ─────▶ │  MCP tools   │
│  → draw / highlight  │   direct    │  → <project>/.shotbridge/ │        │  + hook      │
│  → "make 1 bigger"   │ ◀────────── │  → optional `claude -p`   │ ◀───── │  + headless  │
│ status / summary     │             └───────────────────────────┘        └──────────────┘
└──────────────────────┘
```

The connection is direct: phone to your own computer over the local network (or Tailscale). No cloud relay, no account. A token from the pairing QR code guards every request.

## What's in here

| Folder | What |
|---|---|
| `bridge/` | Node.js companion: LAN server, Bonjour advertising, QR pairing, MCP server for Claude Code, a Claude Code hook, and optional headless dispatch. Tested (`npm test`). |
| `ios/` | SwiftUI app (iOS 17+) with a PencilKit editor, a Share Extension for the screenshot preview, and a Shortcuts/Back Tap action. Generated with XcodeGen. |

## 1. Computer side

```bash
cd ShotBridge/bridge
npm install
npm install -g .          # puts `shotbridge` on your PATH

cd ~/code/my-app          # each project you want to send screenshots to
shotbridge add            # register it (add --dispatch to allow auto-runs, see below)
claude mcp add shotbridge -- shotbridge mcp

shotbridge serve          # leave running; prints the pairing QR code
```

`serve` listens on port 7337 and advertises `_shotbridge._tcp` over Bonjour. Use `shotbridge pair` to show the QR code again and `shotbridge rotate-token` to unpair every phone.

### How Claude Code gets the screenshot

Captures land in `<project>/.shotbridge/inbox/<id>/`, which holds `annotated.png`, `original.png`, `capture.json` and `brief.md`. The folder has its own `.gitignore`, so nothing gets committed. Claude Code can pick them up in three ways:

1. **MCP tools** (from `claude mcp add` above):
   - `list_screenshots` lists what you sent.
   - `get_screenshot` returns the image(s), your request and every numbered area with its percentage and pixel coordinates.
   - `resolve_screenshot` marks it done with a summary, which the phone then shows.

   There's also the slash command `/mcp__shotbridge__latest`. Or just say "look at the screenshot I sent".

2. **Hook**: an open session notices new screenshots on its own. Add this to the project's `.claude/settings.json` (or your user settings):

   ```json
   {
     "hooks": {
       "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "shotbridge hook" }] }],
       "SessionStart":     [{ "hooks": [{ "type": "command", "command": "shotbridge hook" }] }]
     }
   }
   ```

   After you send from the phone, typing "fix this" in the terminal is enough.

3. **Auto-run (opt-in)**: `shotbridge add --dispatch` lets the phone's **"Start Claude Code now"** toggle run `claude -p` headless in that project, using `--permission-mode acceptEdits`. The phone shows "working…" and then Claude's summary. The run's log is saved to `claude.log` next to the capture. It edits files without asking, so turn it on only for projects where that's OK, and review with `git diff`.

## 2. iPhone side

```bash
brew install xcodegen
cd ShotBridge/ios
xcodegen generate && open ShotBridge.xcodeproj
```

1. Set your **Team** and change `SHOTBRIDGE_BUNDLE_ID` and `SHOTBRIDGE_APP_GROUP` in `project.yml` to IDs you own. The app and the Share Extension share the pairing through that App Group and a keychain group.
2. Run it on your phone, then open **Settings → Scan QR code** and point it at the `shotbridge serve` output. Scanning the QR code with the Camera app works too.
3. Allow **Local Network** when iOS asks. Without it the phone can't reach your computer.

### Using it

- **From the screenshot preview**: take a screenshot, tap the thumbnail, then **Share → ShotBridge**.
- **In the app**: tap **Mark up latest screenshot**, or pick one from the grid.
- **Double-tap the back of the phone**: go to Settings → Accessibility → Touch → Back Tap and pick the *Mark Up Latest Screenshot* shortcut. Siri and the Action Button can use it too.

The editor has three tools:

- **Mark area** drags numbered boxes.
- **Draw** is a pen that works with a finger or Apple Pencil.
- **Highlight** adds see-through highlighter strokes.

There are also colours, undo, and select-to-delete. On the next screen you write the request, add an optional note per numbered area, pick the project and send.

## Security notes

- The bridge only accepts requests that carry the pairing token. It uses constant-time comparison, and the token lives in the iOS Keychain. The traffic itself is plain HTTP, so use it on networks you trust, or over Tailscale, which encrypts it.
- Captures are written only into folders you registered with `shotbridge add`.
- Headless runs are off unless you pass `--dispatch` for that project.

## Bridge HTTP API (v1)

| Method | Path | |
|---|---|---|
| GET | `/v1/health` | No auth. Used for discovery. |
| GET | `/v1/projects` | Registered projects (`id`, `name`, `dispatch`, `pending`) |
| POST | `/v1/captures` | `{ projectId, prompt, dispatch, image: { annotated, original, width, height, scale }, annotations: [{ index, kind, rect: {x,y,w,h} (0–1), note, color }], hasDrawing, device }` with images as base64 PNG/JPEG |
| GET | `/v1/projects/:pid/captures[/:id]` | Status: `new` → `seen` → `working` → `done` / `failed`, plus `resolution.summary` |
