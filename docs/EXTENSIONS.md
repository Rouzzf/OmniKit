# OmniKit Community Extensions (`omnikit-extension.json`)

OmniKit **v1.1.0+** lets anyone extend the `⌥ Space` Command Palette with lightweight local scripts packaged alongside a single `omnikit-extension.json` manifest — **zero Xcode rebuilds, zero npm runtime, zero Apple Developer account required**.

---

## Quick Start

1. Browse or copy an example from [`examples/extensions/`](../examples/extensions/):
   - `git-repo-pulse` (trigger `gpulse`) — inspects branch, dirty files, and recent commits in a local Git repository.
   - `port-health-check` (trigger `probe`) — probes `127.0.0.1:<port>` and prints the owning `lsof` process.
   - `url-slugify` (trigger `slug`) — transforms arbitrary text into a lowercase kebab-case slug and copies it to the clipboard.
2. Open **OmniKit → Settings (`⌘ ,`) → Modules → Community Extensions → Import Extension…** and select a folder containing `omnikit-extension.json` (or drop it directly into `~/Library/Application Support/OmniKit/Extensions/<id>/`).
3. Inspect the script source directly inside Settings before enabling it.
4. Press `⌥ Space` and type the extension name, keyword, or `trigger argument` (for example `slug Hello OmniKit 1.1` or `probe 8080`).

---

## Manifest Schema (`omnikit-extension.json`)

| Field | Type | Required | Description |
| :--- | :--- | :---: | :--- |
| `id` | `string` | Yes | Unique extension identifier (e.g. `url-slugify`). |
| `name` | `string` | Yes | Display name in Settings & Command Palette. |
| `description` | `string` | Yes | Short one-line summary shown under the title. |
| `entryScript` | `string` | Yes | Relative script filename inside the extension folder (e.g. `run.sh`, `run.py`). Path traversal (`..`, `~`, leading `/`, `\`) is rejected. |
| `version` | `string` | No | Semantic version (defaults to `"1.0.0"`). |
| `author` | `string` | No | Author or organization name. |
| `interpreter` | `string?` | No | Optional interpreter binary (e.g. `/bin/bash`, `/usr/bin/python3`, `/usr/bin/env`). If omitted, `entryScript` is executed directly. |
| `trigger` | `string?` | No | Short prefix trigger in `⌥ Space` (e.g. `"slug"`, `"probe"`). Typing `<trigger> <arg>` binds `<arg>` automatically. |
| `keywords` | `[string]` | No | Extra fuzzy-search keywords in `⌥ Space`. |
| `sfSymbol` | `string?` | No | SF Symbol icon name shown beside the command. |
| `outputMode` | `string` | No | One of `preview` (default floating HUD), `clipboard` (copies stdout), `toast` (brief HUD banner), or `openURL` (opens stdout URL). |
| `argument` | `object?` | No | Optional argument specification: `{ "name": "...", "placeholder": "...", "required": true\|false }`. |
| `homepage` | `string?` | No | Optional project/docs URL. |

---

## Execution Environment & Security

- **Working Directory**: OmniKit sets `currentDirectoryURL` to the extension's folder (`~/Library/Application Support/OmniKit/Extensions/<id>/`).
- **Argument Passing**: When an argument is supplied in `⌥ Space`, OmniKit passes it in **both**:
  - `OMNIKIT_ARG` environment variable
  - `argv[1]` positional CLI argument
- **Timeout Guard**: Every extension process is terminated automatically if it runs longer than **10 seconds**.
- **Path Containment**: `entryScript` must stay strictly inside the extension directory; symlinks/paths escaping the folder are rejected.
- **Transparency**: Settings displays the raw script contents before and after installation so users can audit third-party scripts easily.
