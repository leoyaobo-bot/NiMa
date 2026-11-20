# Happy Horse

[简体中文](README.md)

Happy Horse is a macOS menu bar app for everyday office and file tasks. It offers offline PDF conversion, sleep prevention, and menu bar icon management.

## Install and use

Requires an Apple silicon Mac running macOS 15 or later. Download the DMG from [GitHub Releases](https://github.com/leoyaobo-bot/NiuMa/releases), drag Happy Horse into Applications, and launch it. Click the Happy Horse icon in the menu bar to open the tools panel.

The app follows the system language and light or dark appearance. It supports English and Simplified Chinese.

### PDF Conversion Tool

- Import one PDF, DOC, DOCX, PPT, PPTX, TXT, PNG, JPG, or JPEG file using the file picker or drag and drop.
- Select pages in the preview and export them in their original order as one standard or scanned PDF. Preview text watermarks and timestamps live.
- The app bundles the converters, so conversions work offline from the first use, with no Office installation required.

### Keep Awake

Turn this on to prevent idle sleep and keep the display awake. Turn it off or quit Happy Horse to restore normal system behavior.

### Menu Bar Manager

- Select **Enable Accessibility** and grant access in System Settings. Happy Horse automatically rechecks access and loads the icon list.
- Click an icon to hide or restore it. Active apps show their original colors, inactive items are gray, and a red badge marks hidden items.
- Happy Horse remembers which items you hid, attempts to restore them on quit, and reapplies your saved choices when it starts again.
- Compatibility depends on the menu bar controls exposed by macOS and each app. The main Codex icon and Sogou’s own icon could not be hidden reliably in current testing.

## Build locally

Install the Apple Command Line Tools and place the separately supplied offline components at `Resources/OfflineOffice.dmg` and `Resources/LegacyOffice.dmg`. The source repository does not include these binaries.

```bash
./scripts/build.sh
./scripts/test-pdf.sh
./scripts/package-dmg.sh
```

Build outputs are in `build/`. Local builds use ad hoc signing by default. Set `NIUMA_SIGN_IDENTITY` to choose a signing identity. Verify Developer ID signing and Apple notarization before distributing a build to customers.
