# Happy Horse

[简体中文](README.md)

Happy Horse is a macOS menu bar platform for everyday office and file tasks. Click its menu bar icon to use your enabled tools. PDF Conversion and Keep Awake are available in English and Simplified Chinese, with support for the system’s light and dark appearances.

## Choose a version

| Version | Getting started |
| --- | --- |
| [v0.1.3 installer](https://github.com/leoyaobo-bot/NiuMa/releases/tag/v0.1.3) | Download the DMG, drag Happy Horse into Applications, and launch it. This release includes both tools in its menu. |
| Current source (host build 14) | Build the plugin platform using the instructions below, then install tools from Manage Plugins. The market reads a local signed catalog and works offline. |

Both versions require an Apple silicon Mac running macOS 15 or later.

## Install and manage plugins

1. Open **Happy Horse → Manage Plugins → Plugin Market**. If your market files are separate from the app, click **Choose Market Folder…** and select the folder containing `catalog.json` and its packages.
2. Click **Install** or **Update**. The button is disabled and shows progress while the operation runs, then changes to **✓ Installed**. You can also use **Install from File…** to import a signed `.hhplugin` package. New and updated tools are available without restarting Happy Horse.
3. Under **Installed**, enable or disable a tool, select **View Permissions** to adjust individual permissions, or use the **…** menu to uninstall. The market shows the available version and Installed shows your local version. Both list the author and package size for that version.

| Plugin | What it does |
| --- | --- |
| PDF Conversion Tool | Choose or drop one PDF, DOC, DOCX, PPT, PPTX, TXT, PNG, JPG, or JPEG file. Select pages from the thumbnails, preview text watermarks or timestamps, and export the selected pages in their original order as a standard or scanned PDF. The plugin includes the converters for offline use from the first launch. |
| Keep Awake | Turn on the menu switch to prevent idle sleep and keep the display awake. Turn it off or quit Happy Horse to restore normal system behavior. |

On first use, Happy Horse asks whether the plugin may process selected files or control idle sleep. Both tools work without macOS Accessibility permission.

## Build from source

Install the Xcode Command Line Tools and run this command at the repository root:

```sh
./scripts/build.sh
```

Open `build/快乐马.app` and use **Install from File…** to select the adjacent `KeepAwake.hhplugin`. This signed example is included in the repository.

To build the complete local market, maintainers also need Python 3, OpenSSL 3, the signing key corresponding to the host’s trusted publisher, and the separately supplied `Resources/OfflineOffice.dmg` and `Resources/LegacyOffice.dmg`. Set `NIUMA_PLUGIN_SIGNING_KEY` and `NIUMA_OPENSSL`, then run:

```sh
./scripts/build-pdf-plugin.sh
python3 scripts/build-market.py build --key "$NIUMA_PLUGIN_SIGNING_KEY" --openssl "$NIUMA_OPENSSL"
./scripts/test-market.sh build
./scripts/test-pdf.sh
```

Local host builds use ad hoc signing by default. Set `NIUMA_SIGN_IDENTITY` to select a signing identity. Run `./scripts/test-plugins.sh` to test installation, upgrades, permissions, and removal of the sample. To create your own plugin, start with the [plugin author guide](docs/plugins/README.en.md).
