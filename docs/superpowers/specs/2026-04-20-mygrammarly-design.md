# MyGrammarly Design Spec

## Overview

A macOS MenuBar app that provides real-time, system-wide English grammar checking powered by a local Ollama model (Gemma 3 12B). Monitors text input in any application via macOS Accessibility API and displays errors with one-click fix in a dropdown panel.

## Requirements

- **Platform**: macOS (non-sandboxed, local use only)
- **Language**: English only
- **LLM**: Local Gemma 3 12B via Ollama (localhost:11434)
- **Scope**: System-wide, all applications (native + browser)

## Architecture

Four modules with clear boundaries:

```
┌──────────┬──────────────┬──────────────┬────────────┐
│ AXMonitor│ GrammarEngine│ OllamaClient │ UILayer    │
│          │              │              │            │
│ Focus &  │ Debounce     │ HTTP POST to │ MenuBar    │
│ text     │ Diff detect  │ Ollama API   │ icon +     │
│ change   │ Result cache │ JSON parse   │ dropdown   │
│ listener │              │              │ panel      │
└──────────┴──────────────┴──────────────┴────────────┘
```

### AXMonitor

- Creates system-wide AXUIElement
- Observes `kAXFocusedUIElementChangedNotification` to track active text field
- Observes `kAXValueChangedNotification` for text changes
- Reads text via `kAXValueAttribute`
- Writes corrections via `AXUIElementSetAttributeValue`, fallback to simulated Cmd+C/V

### GrammarEngine

- Receives raw text from AXMonitor
- Debounces: triggers check 500ms after last text change
- Diff detection: skips if text unchanged since last check
- Sends text to OllamaClient, receives structured error list
- Manages current error state, notifies UILayer on change

### OllamaClient

- POST to `http://localhost:11434/api/generate`
- Model: `gemma3:12b`
- System prompt instructs JSON-only output: array of `{word, position, correction, reason}`
- Parses response, validates JSON structure
- Handles timeout/connection errors gracefully

### UILayer

- **MenuBar icon**: gray checkmark (clean), red + badge (errors), spinner (checking), gray dash (inactive)
- **Dropdown panel**: list of errors, each with original → correction, reason, Fix button
- **Fix All** button at bottom
- **Pause/Resume** toggle
- **Settings**: Ollama URL, model name, debounce interval, excluded apps list

## Data Flow

```
User types in any app
  → AXMonitor: kAXValueChanged fires
  → GrammarEngine: debounce 500ms, diff check
  → OllamaClient: POST /api/generate with full text
  → GrammarEngine: parse errors, update state
  → UILayer: update badge count, populate error list
  → User clicks Fix → AXMonitor: SetAttributeValue (or Cmd+C/V fallback)
```

## Text Replacement Strategy

1. **Primary**: `AXUIElementSetAttributeValue(element, kAXValueAttribute, correctedText)` — direct, no clipboard pollution
2. **Fallback**: Save clipboard → write corrected text to clipboard → simulate Cmd+A, Cmd+V → restore clipboard
3. **Fix order**: When fixing all, replace from end-of-text to start to avoid position shifting

## Ollama Prompt Design

```
System: You are a strict English grammar and spelling checker.
Check the following text and return ONLY a JSON array of errors.
Each error object has these fields:
- "original": the exact wrong text as it appears
- "correction": the corrected text
- "reason": brief explanation (under 10 words)
- "offset": character offset from start of text
- "length": character length of the error

If no errors found, return [].
Do not include any text outside the JSON array.
```

## UI Detail

### MenuBar States
| State | Icon | Badge |
|-------|------|-------|
| No active text field | Gray dash | None |
| Clean (no errors) | Gray checkmark | None |
| Checking | Spinner | None |
| Errors found | Red icon | Error count |

### Dropdown Panel
- Width: 320pt, max height: 400pt (scrollable)
- Header: app name + pause button
- Error rows: original → correction, reason, Fix button
- Footer: Fix All button
- Click outside to dismiss

### Settings (accessible from panel)
- Ollama base URL (default: http://localhost:11434)
- Model name (default: gemma3:12b)
- Debounce interval (default: 500ms)
- Excluded apps (bundle IDs, e.g., com.apple.Terminal)

## Tech Stack

- **Language**: Swift
- **UI**: SwiftUI + AppKit (NSStatusItem for MenuBar, NSPopover for panel)
- **Accessibility**: ApplicationServices framework (AXUIElement)
- **Networking**: URLSession (to Ollama HTTP API)
- **Build**: Xcode project, no SPM dependencies for v1

## Non-Goals (v1)

- No inline red underline overlay (Phase 2)
- No browser extension (Phase 2)
- No multi-language support
- No cloud LLM fallback
- No Mac App Store distribution

## Future Upgrades (Phase 2+)

- Transparent overlay window for inline underlines (kAXBoundsForRangeParameterizedAttribute)
- Browser extension with DOM-level highlighting
- Scroll/resize tracking for overlay
- Additional LLM providers (Claude API, OpenAI)
