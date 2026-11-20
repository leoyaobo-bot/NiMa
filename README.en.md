# Happy Horse

[简体中文](README.md)

Happy Horse is a macOS menu bar app for everyday office and file tasks. Its main feature today is offline PDF conversion, with page selection and text watermarks.

## Install and use

Requires an Apple silicon Mac running macOS 15 or later.

Open the DMG, drag Happy Horse into Applications, then launch it. Click the Happy Horse icon in the menu bar and choose **PDF Conversion Tool**.

- Import one PDF, DOC, DOCX, PPT, PPTX, TXT, PNG, JPG, or JPEG file using the file picker or drag and drop.
- Select pages in the preview and export them as one PDF in the original page order. Choose standard or scanned PDF output and preview text watermarks live.
- The app bundles the converters for offline use, including on first launch. The interface follows the system’s language and appearance, with English and Simplified Chinese support.

## Build locally

Install the Apple Command Line Tools and place the separately supplied offline components at `Resources/OfflineOffice.dmg` and `Resources/LegacyOffice.dmg`. The source repository does not include these binaries.

```bash
./scripts/build.sh
./scripts/test-pdf.sh
./scripts/package-dmg.sh
```

Build outputs are in `build/`. The packaging script creates a DMG for local testing. Customer distribution requires Developer ID signing and Apple notarization.
