# Happy Horse plugin author guide

[简体中文](README.md)

**Design preview · November 22, 2026.** Happy Horse 0.1.3 ships with PDF conversion and Keep Awake. The plugin editor, installer, and submission workflow described below are planned features. Use this guide to understand the authoring workflow. The first plugin-enabled release will define the supported package format, action names, and controls.

## Build a text counter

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
