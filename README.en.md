# Happy Horse

[简体中文](README.md)

**Build a tool with AI that works the way you do. Keep it in your Mac menu bar.**

Happy Horse is a macOS menu bar platform for third-party apps. Install a tool someone else has made, or build your own with the AI coding assistant you already use. A tool can be as small as a switch or have a window of its own. Keep it for yourself, or share it with someone who needs it too.

## Start with something you wish your Mac could do

Say you're presenting in a meeting and keep nudging the mouse so the display stays on. Here's what you might ask your AI assistant:

> @NiuMaStore Make me a switch for presentations and put it in the Happy Horse menu. When it's on, keep my display awake even if I don't touch the computer for an hour. When I turn it off, restore my usual sleep settings. Show me the prototype first.

Open **Settings → Quick Start** in Happy Horse. Copy the installation prompt in the first step and send it to your AI coding assistant to install the NiuMaStore skill. In the second step, edit the example to describe your own idea, click **Copy for AI**, and paste it into the same chat.

Once you've tried the prototype, you might ask, “Can you add an option to turn it off automatically after 30 minutes?” When it feels right, ask the assistant to implement and package it. **Drag the resulting `.phk` file into App Management**, confirm the installation, and open your tool from the Happy Horse menu. To change it later, describe the change to your assistant and install the updated package.

## Pick up a ready-made tool

Open **Settings → App Management → App Market** to search for and install apps. Happy Horse ships as the platform alone, so you choose which tools take up space on your Mac.

| In the market | What you can do with it |
| --- | --- |
| Keep Awake | Flip the menu switch before presenting to keep your Mac and display awake while idle. Switch it off afterwards to restore your usual sleep settings. |
| PDF Conversion Tool | Drag a Word document, PowerPoint presentation, or image into the window. Preview it, select pages, add a watermark, and export a PDF. Conversion works offline once installed. |

Update individual tools in the market. Under **App Management → Installed**, you can review permissions, disable a tool, or uninstall it. [Browse the NiuMaStore catalog](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/apps)

## Share it with someone who needs it

Send a colleague the signed `.phk` file and they can drag it into Happy Horse to install it. To reach more people, expand the optional third step in Quick Start and ask your assistant to submit the app to NiuMaStore using **your own GitHub account**. Once reviewed and published, the app is available in the market. You can submit updates under the same author identity. [Submit an app](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/submissions)

## For app authors and platform developers

- **Build your own app.** Keep its code and resources in a separate project and bundle them in a `.phk`. Happy Horse supports offline web tools, native menu switches, and native window apps. You can bring an existing tool to Happy Horse without editing the host's source. [NiuMaStore skill](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/skill/niuma-app) · [Author guide](docs/plugins/quick-start.en.md) · [Native window integration (Chinese)](docs/plugins/native-window.md)
- **Work on Happy Horse itself.** This repository contains the menu bar interface, settings, app installation and runtime, permissions, and updates. The two featured tools are maintained separately. Installing either from the market requires **Happy Horse build 24 or later**.

On an Apple silicon Mac running macOS 15 or later, install the Xcode Command Line Tools. From this directory, build and check the platform bundle:

```sh
./scripts/build.sh
bash scripts/test-host-bundle.sh
```

The app is at `build/快乐马.app`. Happy Horse checks for client updates at launch. When one is available, click the up-arrow next to Settings in the menu panel to download, verify, install, and reopen the app. Run it from a writable folder. [Client releases](https://github.com/leoyaobo-bot/HappyHorse-Releases/releases)

<details>
<summary>Platform test channel and distribution</summary>

Builds use the stable update channel by default. Run `NIUMA_UPDATE_CHANNEL=test ./scripts/build.sh` to build for the test channel. For distribution, set `NIUMA_SIGN_IDENTITY` to your Developer ID Application signing identity, then run `./scripts/package-dmg.sh` with the same identity and a configured Keychain notary profile in `NIUMA_NOTARY_PROFILE`.

</details>
