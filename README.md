# MyGrammarly

A lightweight, free alternative to Grammarly for macOS. System-wide grammar checking with inline underlines, hover-to-fix tooltips, and AI-powered style polishing.

**78MB memory, zero subscription fees.**

## Features

- **System-wide grammar checking** — works in any app (Notes, Mail, Safari, etc.) via macOS Accessibility API
- **Inline red underlines** — errors highlighted directly under your text, just like Grammarly
- **Hover tooltips** — mouse over an underline to see the suggestion, click to fix or ignore
- **Format-preserving fixes** — corrections replace only the error text, keeping your formatting intact
- **Style polishing** (tan underlines) — AI-powered sentence rewriting for wordiness, passive voice, and redundancy
- **Smart filtering** — skips code editors, terminals, technical content (IPs, URLs, commands)
- **MenuBar app** — lives in your menu bar, no Dock icon

## Architecture

```
Grammar check:  AXMonitor → GrammarEngine (0.5s debounce) → LanguageTool cloud API → red underlines
Style polish:   AXMonitor → GrammarEngine (3.0s debounce) → OpenRouter LLM API    → tan underlines
```

| Layer | Provider | Cost | Speed |
|-------|----------|------|-------|
| Grammar/spelling | LanguageTool cloud API | Free | ~100ms |
| Style polishing | OpenRouter (Qwen Turbo) | ~$0.03/M tokens | ~2s |

## Prerequisites

- macOS 14.0+
- Swift 5.9+ (Xcode 15+)
- Accessibility permission (granted on first launch)
- OpenRouter API key (for style polishing, optional)

## Build & Run

```bash
cd MyGrammarly
swift build -c release
```

### Run from terminal (easiest, inherits terminal's Accessibility permission):
```bash
./MyGrammarly/.build/release/MyGrammarly
```

### Package as .app:
```bash
# Create app bundle
APP="$HOME/Applications/MyGrammarly.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MyGrammarly "$APP/Contents/MacOS/"

# Info.plist (LSUIElement=true hides from Dock)
cat > "$APP/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MyGrammarly</string>
    <key>CFBundleIdentifier</key><string>com.dashan.MyGrammarly</string>
    <key>CFBundleName</key><string>MyGrammarly</string>
    <key>CFBundleVersion</key><string>1.0.0</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>MyGrammarly needs Accessibility access to monitor text input and apply corrections.</string>
</dict>
</plist>
EOF

# Sign (ad-hoc)
codesign --force --deep --sign - "$APP"

# Grant Accessibility: System Settings → Privacy & Security → Accessibility → add MyGrammarly.app
open "$APP"
```

> **Note:** Re-signing the app resets Accessibility permissions. Avoid rebuilding the .app unnecessarily.

## Configuration

### OpenRouter API key (for style polishing)

Set via environment variable:
```bash
export OPENROUTER_API_KEY="sk-or-v1-..."
```
Or it falls back to the built-in key.

### Excluded apps

IDEs and terminals are excluded by default. Edit the list in Settings (click MenuBar icon → gear icon) or modify `AppState.swift`.

## Project Structure

```
MyGrammarly/Sources/MyGrammarly/
├── MyGrammarlyApp.swift          # App entry, MenuBar setup
├── AppState.swift                # @Observable shared state
├── AppCoordinator.swift          # Wires everything together
├── DebugLog.swift                # File-based debug logging (/tmp/mygrammarly.log)
├── Models/
│   └── GrammarError.swift        # Error model (.grammar / .polish)
├── Services/
│   ├── AXMonitor.swift           # Accessibility API: text field monitoring
│   ├── GrammarEngine.swift       # Debounce + diff + async check orchestration
│   ├── LanguageToolClient.swift  # LanguageTool cloud API + tech content filtering
│   ├── PolishClient.swift        # OpenRouter LLM API for style rewriting
│   ├── TextReplacer.swift        # AX SetValue (format-preserving) + clipboard fallback
│   └── UnderlineOverlay.swift    # Transparent overlay window + per-line underlines
└── Views/
    ├── ErrorListView.swift       # MenuBar popover error list
    ├── ErrorRowView.swift        # Single error row
    ├── FixTooltipWindow.swift    # Hover tooltip with Fix/Ignore buttons
    ├── SettingsView.swift        # Settings panel
    └── UnderlineView.swift       # NSView that draws colored underlines
```

## How It Works

1. **AXMonitor** listens for `kAXValueChangedNotification` on the frontmost app's text field
2. Text changes are debounced and sent to two parallel engines:
   - **GrammarEngine** (0.5s) → LanguageTool API → grammar/spelling errors (red)
   - **GrammarEngine** (3.0s) → PolishClient → style suggestions (tan)
3. **UnderlineOverlay** queries `kAXBoundsForRangeParameterizedAttribute` to get screen coordinates of each error
4. A transparent `NSWindow` draws colored underlines at the correct positions
5. **Global mouse monitor** detects hover over underlines and shows a `FixTooltipWindow`
6. **TextReplacer** uses `kAXSelectedTextRangeAttribute` + `kAXSelectedTextAttribute` to replace only the error text, preserving formatting

## Limitations

- Requires Accessibility permission (can't be distributed via Mac App Store)
- Some Electron apps (VS Code, Slack) have limited AX support
- Style polishing quality depends on the LLM model
- Re-signing the .app bundle resets Accessibility permissions

## License

Personal use only.
