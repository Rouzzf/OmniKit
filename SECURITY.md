# Security & Privacy Policy

## Local-First Architecture

OmniKit is built to run locally on your macOS device without analytics, telemetry, or user accounts:

- **Zero external tracking**: OmniKit sends no usage statistics or crash telemetry to third parties.
- **Optional network features** only contact endpoints upon explicit user action or enabled tools:
  - **Unified AI Service (`⇧⌘I`, Settings → AI Service, AI Translator)**: Contacts only user-configured BYOK Cloud API endpoints (OpenAI, DeepSeek, OpenRouter, or custom compatible URLs) or local loopback endpoints (`127.0.0.1` Ollama / LM Studio) when explicitly invoked. API keys are encrypted in the macOS login Keychain (`com.omnikit.app.secrets`) and omitted from Schema v2 JSON backups.
  - **Traffic Monitor IP Lookup**: Resolves public/domestic exit IP metadata on demand.
  - **Quick Translator / API Client / Update Check**: Contacts user-triggered endpoints or GitHub Releases API (`api.github.com`) when requested.
  - **Packet Capture (`127.0.0.1:8888`)**: Binds strictly to loopback (`127.0.0.1`) and cleans up any OmniKit-managed system proxy flag automatically on exit or crash recovery.
  - **LAN Share Web Server**: Starts an HTTP server only when explicitly toggled on, enables 4-digit PIN authentication and disables uploads by default, authenticates via `POST /auth` + `HttpOnly; SameSite=Lax` cookie (`303` redirect, zero PIN in URLs), locks out for 60s after 8 failed PIN attempts, enforces path-traversal containment, and validates `"null"`/cross-origin headers on state-changing routes.
  - **Extensions (`omnikit-extension.json`)**: Scripts run with standard user privileges; manifests support a `permissions` capability disclosure list (`filesystem`, `network`, `shell`, `clipboard`, `applescript`), surfaced in Settings alongside full script inspection before enabling.
- **Clipboard Privacy Denylist**: Passwords and sensitive apps (1Password, Bitwarden, Keychain Access, KeePassXC, Apple Passwords, etc.) are filtered out from clipboard history.

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `2.1.x` (macOS 14.0+ Sonoma / Sequoia) | Yes |
| `1.x` / `2.0.x` | Security fixes provided via upgrade to `2.1.x` |

## Reporting a Vulnerability

Please do **not** open a public GitHub Issue for security vulnerabilities (such as privilege escalation, proxy/sandbox escapes, or sensitive data leaks).

Instead, report privately via **GitHub Security Advisories** ("Security" tab -> "Report a vulnerability" in the repository) with:
1. A concise description and reproduction steps.
2. Affected module / source path.
3. Any suggested mitigation or patch.

We aim to acknowledge reports within 48 hours and coordinate a fix before public disclosure.
