# Happy Horse plugin author guide

[简体中文](README.md)

**Current source · host build 14.** To create an installable plugin, open **Manage Plugins → Installed → Create Example…**, fill in the English and Chinese names and descriptions, keep the generated plugin ID, and export the signed package. The sections at the end cover the native example, the signed local market, and the manifest fields. The text counter and public submission workflow below are design proposals.

## Design example: a text counter

The example tool has a multiline input and two live results. It processes text entered in the window, works offline, and requests no permissions.

1. **Create a project.** In plugin management, choose **Create Plugin**, select the tool window template, and enter a tool name and an author display name. Happy Horse creates the project and its identity locally. No account or developer certificate is required.
2. **Describe the tool.** Edit the template yourself, or give an AI assistant the template, the list of supported actions exported by the client, and this prompt.

   > Add a multiline text field. When the input changes, show the character count and line count. Count spaces, exclude line breaks, and report zero lines for empty input. Use only the supplied controls and actions. Preserve the project identity and request no permissions. Return an importable description. If an action is missing, tell me which one.

3. **Preview the result.** Import the description back into the original project and choose **Preview**. Enter “快乐马” on the first line and “Hello” on the second. Expect **8 characters and 2 lines**. Clear the field and check that both counts return to zero. If validation fails, give the assistant the error details and original template.
4. **Install locally.** Choose **Install on This Mac**, reopen the tool from the Happy Horse menu, and repeat the check. You can stop here for personal use.

### What goes into a plugin

The [text counter description](examples/text-count.draft.json) illustrates the proposed structure. The field and action names are provisional. The file cannot be imported into 0.1.3.

| Part | Who supplies it | Example |
| --- | --- | --- |
| Window, inputs, actions, and outputs | The author edits the template, optionally with AI | A multiline input drives two numeric results |
| Permissions and purpose | The author declares each capability | An empty list. Users paste text themselves, so the tool needs no clipboard access |
| Name and listing | The author supplies the content | Prepare an icon, English and Chinese descriptions, and release notes for a market submission |
| Plugin ID, build number, signature, and file digests | Happy Horse manages these | Keep the original project for updates and export the complete package for sharing |

Declarative plugins can use only the controls and actions the client supports. Tools that bundle executables or conversion engines require a separate native component review. Third-party native SDK details depend on verifying runtime isolation.

## Identity and permissions

Creating your first plugin generates a local signing key. The public key fingerprint is your developer ID. The private key stays in Keychain. Each plugin gets a separate ID that survives renaming. Before sharing a release, back up both the project and the signing identity. Restore both when moving to a new Mac. Only public verification information belongs in a submission.

Declare the capabilities your tool uses and explain which user action needs each one. For example, a future scanner would request camera access when the user chooses Scan. If macOS has never asked, Happy Horse identifies the requesting plugin and its purpose before asking the system. Granting access completes that plugin's request. If Happy Horse already has camera access, the user still approves each new plugin separately. Stop the affected operation when access is denied or revoked. An update that adds a permission must wait for fresh consent before using it.

## Share, publish, and update

| Goal | What the author does | What the user sees |
| --- | --- | --- |
| Share privately | Choose **Export Plugin** and send the complete signed package | Recipients can install from a file offline. They see the purpose, permissions, and a personal distribution label indicating the market has not reviewed it |
| Publish in the market | Choose **Export Submission Package**. Include an icon, English and Chinese descriptions, release notes, and steps a reviewer can reproduce. The initial workflow uses manual review. The submission destination will be announced when available | After approval, users can install from the market or import the same market package offline |
| Release an update | Edit the original project, add release notes, preview, and export again. Send the new private package or submit the new market version for review | The plugin ID and signing identity must match, and the build number must increase. Market users can receive an update notification. Offline users can import the newer package |

Market approval applies to the reviewed version. A personal package cannot replace an installed market version. Include all required runtime resources when distributing an offline package.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Create Plugin is missing | Check the client version. This feature is unavailable in 0.1.3 |
| An action is unknown or unsupported | Use the action list from the target client. Give the failing field to the assistant or adjust the feature if the client lacks the required action |
| A private update fails to replace the installed version | Check the original project, signing identity, build number, and whether the installed version came from the market |
| Package integrity or signature verification fails | Export and send a fresh, complete package. Editing the contents after signing invalidates the signature |

## Try the Keep Awake plugin in the local build

In local **0.1.3 build 5**, open **Manage Plugins → Install from File…**, select `KeepAwake.hhplugin` from the build folder, review its origin and purpose, and click **Install**. Available Offline offers the same package. The switch appears immediately and starts off. Turning it on prevents idle system and display sleep. Disabling or uninstalling the plugin or quitting Happy Horse releases the power assertions. Installation and removal work offline without a restart.

Choose **Create Example…** to edit a personal copy. Keep the generated ID, edit the display names, save the JSON description, and export a signed package. The first export creates a local signing identity in Keychain. To update, open the original description, increment `build`, save, and export again. Import the new package on the other Mac after turning off an active Keep Awake switch. This build supports `power.preventIdleSleep`; identity migration, the online market, and general text actions are planned. The [example description](../../Examples/KeepAwake/manifest.json) uses the reserved official ID.

### Build 6 · Native code in the package

Host build 5 accepts declarative packages only. Quit it once and open `build/plugin-runtime/快乐马.app`. In **Manage Plugins → Install from File…**, select the adjacent `KeepAwake.hhplugin`. It can update official plugin build 1 in place. Allow the plugin to control idle sleep when you first turn it on. For a live update, turn its switch off, import `KeepAwake-update.hhplugin`, then turn it back on. The installed build changes from 2 to 3 in the same host session.

Format 2 signs the manifest, permission list, and embedded arm64 Mach-O executable. Both IOKit assertions and their release are implemented in the [plugin source](../../Examples/KeepAwake/worker.c). The host verifies the publisher, enforces per-plugin consent, and manages a restricted worker process via standard input/output. Revoking access or removing the plugin stops the worker. Create Example exports a personal signed package with the reviewed binary and its approval receipt. Modified native code needs a trusted publisher's signature. The [maintainer packer](../../Examples/KeepAwake/pack.py) takes a build number, an existing Ed25519 signing key, an output path and OpenSSL 3. Running `pmset -g assertions` shows the active plugin build in the assertion names.

### Build 8 · Installable window plugins

PDFConversion.hhplugin includes the PDF interface, conversion code and both offline Office images. Packages alongside the host appear under Available Offline. Install from File also accepts packages elsewhere. After installation you can remove the downloaded package and convert offline. The first launch asks for per-plugin permission to process selected files. Close the PDF window before disabling, updating, revoking access or uninstalling.

Format 3 stores a binary header, signed inventory and streamed file contents. The installer checks the trusted publisher, verifies each length and SHA-256 digest, validates the application signature and commits the installation. The installed app reads its own resources. The registry stores only the small signed receipt. Build with scripts/build-pdf-plugin.sh. Legacy declarative toggle packages use an installed Keep Awake native plugin or an adjacent KeepAwake.hhplugin.

### Build 9 · Publish to the local test market

Put signed PDF Conversion and Keep Awake packages in one folder. Run `python3 scripts/build-market.py <folder> --key <publisher-key-path> --openssl <OpenSSL-3-path>`. It checks the package signatures, selects the highest build for each plugin and writes catalog.json atomically. Give updated packages distinct filenames and place them in the folder before regenerating the catalog. Keep the private signing key outside the distribution folder.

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
