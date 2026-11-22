# Happy Horse

[简体中文](README.md)

**Happy Horse is a macOS menu bar platform for everyday office plugins.** Developers package a tool’s code and resources in a standalone `.hhplugin` file. People install the tools they need. Happy Horse verifies signatures, manages permissions, runs plugins, and handles updates. Authors can release a new version of one tool, and users can install or update it without restarting the host.

For example, someone who only wants to keep their Mac awake can install Keep Awake on its own. If they later need to convert a document, they can add PDF Conversion. Its converters ship inside the PDF plugin and work offline from the first use.

## Two plugins, two ways to build a tool

| Plugin type | What the package contains | How the host runs it |
| --- | --- | --- |
| Menu bar switch · Keep Awake | A small executable acquires and releases system and display sleep assertions. [Example source](Examples/KeepAwake/worker.c) | Happy Horse displays a switch based on the manifest. Once the user grants permission, turning it on starts a restricted worker process. Turning it off stops the worker. |
| Standalone window · PDF Conversion | The preview window, page selection, watermarking, and offline Office converters ship together. [Plugin source](Plugins/PDFConversion) | Happy Horse provides the menu entry and opens the plugin’s window after permission is granted. The plugin handles conversion and export. |

## Build and install your first plugin

On an Apple silicon Mac running macOS 15 or later, install the Xcode Command Line Tools and build the host from the repository root:

```sh
./scripts/build.sh
```

1. **Run the official example.** Open `build/快乐马.app`. Under **Manage Plugins → Install from File…**, select the adjacent `KeepAwake.hhplugin`. The Keep Awake switch appears in the menu bar panel.
2. **Make your own package.** Open **Manage Plugins → Installed → Create Example…**. Keep the generated plugin ID, enter the name and description in English and Simplified Chinese, save the description, then choose **Export Plugin…**. Happy Horse signs the package with an author identity stored in your Mac’s Keychain. It creates this identity on your first export without requiring an account.
3. **Try an independent update.** Install your exported plugin. Reopen the saved description, edit its text, increase `build`, and export with the same author identity. Turn off your plugin’s Keep Awake switch, then import the new package. The version changes under **Installed**.

Personal packages made with the template reuse the reviewed Keep Awake executable. New native code requires a trusted publisher’s signature. The current local market lists the two official plugins, PDF Conversion and Keep Awake. For manifest fields, signing rules, and packaging instructions, see the [plugin author guide](docs/plugins/README.en.md).

## Distribution and permissions

- **Share a file.** Send a signed `.hhplugin` to someone who can import it offline with **Install from File…**. Updates keep the plugin ID and publisher identity and use a higher build number.
- **Use a local market.** Place the signed `catalog.json` and its packages in one folder, then select it under **Plugin Market → Choose Market Folder…**. Users can install or update a tool in one click. The completed action shows **✓ Installed**.
- **Manage access per plugin.** Under **Installed → View Permissions**, users can allow PDF Conversion to process selected files or allow Keep Awake to control idle sleep. Plugins can also be disabled or uninstalled from the Installed tab.

### Build the complete market as a maintainer

Prepare Python 3, OpenSSL 3, the signing key corresponding to the host’s trusted publisher, and the separately supplied `Resources/OfflineOffice.dmg` and `Resources/LegacyOffice.dmg`. After building the host, set `NIUMA_PLUGIN_SIGNING_KEY` and `NIUMA_OPENSSL`, then run:

```sh
./scripts/build-pdf-plugin.sh
python3 scripts/build-market.py build --key "$NIUMA_PLUGIN_SIGNING_KEY" --openssl "$NIUMA_OPENSSL"
./scripts/test-market.sh build
./scripts/test-plugins.sh
./scripts/test-pdf.sh
```

## Downloads and versions

This guide covers the plugin platform on `main` (host build 14). Build from source as described above to try it. The published v0.1.3 DMG contains the earlier release with both tools built in. [Download v0.1.3](https://github.com/leoyaobo-bot/NiuMa/releases/tag/v0.1.3)
