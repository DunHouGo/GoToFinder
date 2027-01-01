# GoToFinder

**Listary-style file dialog jumping for macOS**: send Open and Save dialogs straight to the folder you want, plus a quick launcher for apps and folders. Not affiliated with Listary.

[中文](README.md)

![Jump bar below an open dialog](docs/images/overlay-bar.png)

## Features

- **Jump bar** beside file dialogs: current folder, favorites, recent folders and the Finder sidebar. Click to jump, or type to search by Chinese name, full pinyin or initials, with live filtering while the IME is still composing.
- **Auto jump** to the folder you last used in Finder.
- **Quick search** (`⌥Space`): launch apps or open folders, search apps by localized names in any language (Chinese, English, French, Japanese…), pinyin, or English base name, pin apps (`⌘P`), switch modes with `⌘1` / `⌘2`, and add app folders on external drives.

![Quick search](docs/images/quick-search.png)

## Install

macOS 14 or later, Apple silicon or Intel.

[Download the latest release](https://github.com/DunHouGo/GoToFinder/releases/latest). It is not notarized, so on first launch
right-click and choose Open, or allow it in System Settings → Privacy & Security. Or build from source:

```bash
./Scripts/build_app.sh --adhoc
./Scripts/install.sh --launch
```

Grant Accessibility and Input Monitoring when asked. Ad-hoc builds need the permissions again after each rebuild; set `GOTOFINDER_SIGN_IDENTITY` to sign with your own certificate.

## Privacy

The only network request is the daily update check against GitHub, which you can turn off. Nothing is uploaded. History and settings stay on your Mac. Log files contain folder paths.

## License

[Apache-2.0](LICENSE)
