# Build a tool you can install in Happy Horse

Submit an offline web app, a native menu switch such as Keep Awake, or a native window such as PDF Conversion. Happy Horse build 24 or later can install and update native apps from the market. Reviewers check their source, permissions, signatures and behavior on macOS.

Use an Apple silicon Mac running macOS 15 or later and **Happy Horse build 20** (a locally supplied test build). Public build 19 cannot install PHK files. This profile runs a self-contained HTML/CSS/JavaScript page inside a Happy Horse window.

For an existing native macOS app, use the [build 22 native window packager](native-window.md).

Local test build 21 also supports independently signed Swift menu switches. Use its companion packager to initialize a project with `init MyTool --native-switch`, edit the Swift code and run `pack MyTool MyTool-1.phk`. The compiler runs on the author’s Mac. Install the resulting package through App Management. [Native switch guide and example](native-switch.md)

## Build your own

Download [NiuMa-app/skill](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/skill) and extract it into a separate third-party app workspace, then ask “Read niuma-app/SKILL.md and make me a shopping list cleaner that keeps the original order. Show me a clickable preview first.” If your AI has already loaded the skill, ask for niuma-app by name. Once you approve the interaction, the AI can use the bundled packager. The following steps cover manual packaging with the SDK.

Use Git, Python 3 and OpenSSL 3. With Homebrew you can install the latter with `brew install openssl@3`; set PHK_OPENSSL for a custom executable location. From an empty working directory:

```sh
git clone https://github.com/leoyaobo-bot/NiuMaStore.git
python3 NiuMaStore/sdk/phk.py init MyTool
```

Ask your AI: “Build my tool in MyTool/index.html. Include all CSS and JavaScript inline, process only user input and keep the generated ID. Fill in both languages and my author name in manifest.json. Package it with my local signing identity and give me the file path and two tests I can perform inside Happy Horse.”

For a first install, use the starter page generated in `MyTool/index.html`. Edit MyTool/manifest.json: bilingual name (24 characters each) and summary (120 each), authorName (32), a positive build number and the generated stable ID. Then run:

```sh
python3 NiuMaStore/sdk/phk.py pack MyTool MyTool-1.phk
```

The packer prints the file path and author fingerprint. It creates a private signing key at ~/.happyhorse/author.pem, readable only by the current user. Back it up privately along with the project. Override it with --key for a separate author identity. Share only the signed package and public author information.

Install the file in App Management, open it from the menu and run your acceptance cases in the actual window. Close the window to update, disable, or uninstall it. For an update, retain the ID and key, increment build, rebuild and reimport.

## Submit to NiuMaStore

Open a pull request from a fork with the .phk, reviewable source, ID, author fingerprint, release notes and reproducible tests in submissions/APP-ID/. Create the PR while signed in to your own GitHub account. Submit updates and delisting requests from that account. The maintainer records the PR author's GitHub account ID, app ID and signing key for subsequent reviews. The maintainer verifies authorship, inspects the source and the packaged page, test-installs the tool and signs apps/catalog.json. The app retains the author's original signature. Verify the published version by installing it in another compatible client. Updates use the same author and a higher build.

This profile supports one offline HTML page of up to 512 KiB and a signed envelope of up to 1 MiB. There is no host bridge for files, network, camera, shell or native processes. Window apps with offline resources use the build 22 native window profile.

[Market](https://github.com/leoyaobo-bot/NiuMaStore) · [Packager](https://github.com/leoyaobo-bot/NiuMaStore/blob/main/sdk/phk.py)

Place an optional `icon.png` **beside the manifest.json passed to the packager**. Use a static square PNG (256×256 recommended, up to 512×512 and 128 KiB). The packager includes it in the signed package. Use Happy Horse build 23 or later for packages with icons. The menu panel and Installed list use this image offline, with a default when absent. Replace or remove it and increment the build for updates.
