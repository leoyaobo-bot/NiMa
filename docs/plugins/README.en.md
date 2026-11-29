# Happy Horse plugin author guide

[简体中文](README.md)

For a first project, read the [third-party author walkthrough](quick-start.en.md). It includes a complete offline tool, an AI brief and the current limits for installing third-party code, including native PDF tools.

[Installation design proposal (Chinese)](installation-design.md)

<details>
<summary>Historical builds and bundled examples</summary>

## Try the Keep Awake plugin in the local build

In local **0.1.3 build 5**, open **Manage Plugins → Install from File…**, select `KeepAwake.hhplugin` from the build folder, review its origin and purpose, and click **Install**. Available Offline offers the same package. The switch appears immediately and starts off. Turning it on prevents idle system and display sleep. Disabling or uninstalling the plugin or quitting Happy Horse releases the power assertions. Installation and removal work offline without a restart.

Choose **Create Example…** to edit a personal copy. Keep the generated ID, edit the display names, save the JSON description, and export a signed package. The first export creates a local signing identity in Keychain. To update, open the original description, increment `build`, save, and export again. Import the new package on the other Mac after turning off an active Keep Awake switch. This build supports `power.preventIdleSleep`; identity migration, the online market, and general text actions are planned. The example description (`NiuMaPlugs/legacy/keep-awake/manifest.json`) uses the reserved official ID.

### Build 6 · Native code in the package

Host build 5 accepts declarative packages only. Quit it once and open `build/plugin-runtime/快乐马.app`. In **Manage Plugins → Install from File…**, select the adjacent `KeepAwake.hhplugin`. It can update official plugin build 1 in place. Allow the plugin to control idle sleep when you first turn it on. For a live update, turn its switch off, import `KeepAwake-update.hhplugin`, then turn it back on. The installed build changes from 2 to 3 in the same host session.

Format 2 signs the manifest, permission list, and embedded arm64 Mach-O executable. Both IOKit assertions and their release are implemented in the plugin source (`NiuMaPlugs/legacy/keep-awake/worker.c`). The host verifies the publisher, enforces per-plugin consent, and manages a restricted worker process via standard input/output. Revoking access or removing the plugin stops the worker. Create Example exports a personal signed package with the reviewed binary and its approval receipt. Modified native code needs a trusted publisher's signature. The maintainer packer (`NiuMaPlugs/legacy/keep-awake/pack.py`) takes a build number, an existing Ed25519 signing key, an output path and OpenSSL 3. Running `pmset -g assertions` shows the active plugin build in the assertion names.

### Build 8 · Installable window plugins

PDFConversion.hhplugin includes the PDF interface, conversion code and both offline Office images. Packages alongside the host appear under Available Offline. Install from File also accepts packages elsewhere. After installation you can remove the downloaded package and convert offline. The first launch asks for per-plugin permission to process selected files. Close the PDF window before disabling, updating, revoking access or uninstalling.

Format 3 stores a binary header, signed inventory and streamed file contents. The installer checks the trusted publisher, verifies each length and SHA-256 digest, validates the application signature and commits the installation. The installed app reads its own resources. The registry stores only the small signed receipt. Build with `NiuMaPlugs/pdf-conversion/scripts/build.sh`. Legacy declarative toggle packages use the installed official Keep Awake native plugin. Starting with build 15, the host loads only installed plugins.

### Build 9 · Publish to the local test market

Put signed PDF Conversion and Keep Awake packages in one folder. Run `python3 scripts/build-market.py <folder> --key <publisher-key-path> --openssl <OpenSSL-3-path>`. It checks the package signatures, selects the highest build for each plugin and writes catalog.json atomically. For online distribution, serve the catalog and listed packages from one HTTPS directory. Enter its catalog URL in Manage Plugins → Market Source → Set Online Market…. Give updated packages distinct filenames and place them in the folder before regenerating the catalog. Keep the private signing key outside the distribution folder.

Open Manage Plugins → Plugin Market and choose Check for Updates. Install and Update each require one click. Close an active plugin before updating. The client checks the signed catalog, package digest, identity and build. Standalone offline import retains its confirmation step, and installing from the market preserves first-use permissions. This test market works without a network connection.

## Names and descriptions for installation (host build 11 and later)

Provide a tool name (`name`, up to 50 characters per language) and a one-sentence description (`summary`, up to 240 characters per language) in the manifest. Both English and Simplified Chinese are required. Describe what people can do with the tool.

```json
{
  "name": {"zh-Hans": "防止休眠", "en": "Keep Awake"},
  "summary": {"zh-Hans": "打开开关后，让 Mac 在闲置时保持唤醒和亮屏。", "en": "Turn on the switch to keep your Mac and display awake while idle."}
}
```

The market listing and Install from File dialog share this signed copy. The dialog shows **Install “{tool name}”?**, the description, and **Cancel** and **Install** buttons. An update uses **Update** in the title and action. Previously signed packages remain installable. Add both descriptions before exporting a new version or listing it in the market.

Starting with host build 13, personal packages can include an optional signed `"authorName": "Studio name"` (up to 50 characters). Older personal packages display “Unnamed author”. The version comes from `build`, and size refers to the complete package for that version.

</details>
