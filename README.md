# The Small Things

A Safari extension for Mac with small time savers. Press **Control + S**, click the Safari toolbar button, or choose **The Small Things** from Safari's right-click menu.

| Key | Tool | What it does |
| --- | --- | --- |
| R | Make reminder | Reads the date in highlighted text and adds it to Reminders with an alert |
| T | Paste as table | Copies a selection or your clipboard as rows that paste cleanly into a spreadsheet |
| C | Copy as citation | Copies a web link or an APA 7 or MLA 9 citation with editable source details |
| O | Copy text from screen | Drag a box over the visible page to copy the text in it, using on-device OCR |
| F | Fill from profile | Saved details fill form fields one key at a time |
| N | Name a file | Renames a file from your pattern and can file it by class |
| P | PDF tools | Merge, keep selected pages, or compress |
| I | Image tools | Resizes an image or removes its background and saves a transparent PNG |
| D | Default apps | Sets which app opens a file type |
| S | Settings | Profiles, classes, naming pattern, and the bubble |

## Quick menus

### Standalone Mac app

- Launch **TheSmallThings.app** once per session. The grid icon in the menu bar opens Quick Actions, Settings, or Quit. To start automatically, add the app to Login Items in System Settings.
- Press **Control + S** outside Safari. This overrides that key in other apps while running. Remove any previous shortcut assigned to **Open The Small Things** in Keyboard → Keyboard Shortcuts → Services if it conflicts. Safari uses its extension when enabled and the Mac popup otherwise.
- The menu bar’s **Right-Click Tools** switch shows a separate **The Small Things** section beside another app’s regular menu. Right-click or Control-click to show it. Shift + right-click skips it. Click × or click outside to dismiss it. The macOS Services entry remains available.
- This section runs without a browser extension. Right-clicking a selection offers text tools, a link offers citation and link actions, and an image offers resizing, background removal, and text recognition. Files offer naming and path actions, with PDF tools for PDFs. **More Tools** opens the full shortcut menu with the clicked item. If the app can’t identify the item, it offers **Use Clipboard** and **More Tools**. To tailor it to the clicked file, image, or selected text, choose **Allow Access to Clicked Items…** from the grid menu and enable TheSmallThings in Privacy & Security → Accessibility. Some apps expose limited information. For an image without a file URL, Image Tools captures its visible rectangle with Screen Recording permission.
- **Option + right-click** requests the standalone popup. **Control + S** opens the full menu.
- All ten tools appear in Quick Actions. Press a letter from the table above or click a tool. The shortcut uses selected text if accessible and otherwise reads the clipboard. **D** opens Settings, where you can change default apps.
- **O** requires Screen Recording access. Drag a rectangle to copy recognized text. Escape cancels capture.
- **F** manages local profiles. Focus a field before using Control + S. With Accessibility permission, Fill inserts the value in supported fields. Otherwise it copies the value. Mac profiles and naming preferences are separate from Safari’s. Profiles are stored unencrypted.
- **N**, **P**, and **I** use selected or copied files, or you can choose files in the tool. Output goes to Downloads unless you specify a class folder. Set the main class folder in Settings.

### Safari extension

- In Safari, right-click selected text, an image, or a link and choose **The Small Things** for actions specific to that item. The ••• button is off by default. Enable it in the extension’s Settings to show it only after a right-click on a selection, image, or link. Moving away dismisses it.
- For citations, review the page title, author, and date before copying. For a pasted link, click **Load page details** or enter them yourself. Rich-text paste preserves citation italics.
- For transparent images, choose **Remove background** in Image tools or in the quick menu. Processing runs on the Mac, and the PNG is saved to Downloads.

## Build and install

Requires Xcode and XcodeGen (`brew install xcodegen`).

```sh
./scripts/build.sh
open build/TheSmallThings.app
```

Then, in Safari:

1. Open Settings > Advanced and turn on **Show features for web developers**.
2. Open Settings > Developer and turn on **Allow unsigned extensions**.
3. Open Settings > Extensions, turn on **The Small Things**, and allow it on all websites.

This build has no developer certificate, so Safari turns off **Allow unsigned extensions** every time it quits. To avoid this, sign in to Xcode with an Apple ID and set a signing team in `project.yml`.

If you use **Safari → Settings → Developer → Add Temporary Extension…**, choose the `Extension/Resources` folder. That folder contains the extension's `manifest.json` at its root. Safari removes a temporary extension after 24 hours or when Safari quits. Use the bundled app for features that communicate with the Mac app, including clipboard actions, Reminders, OCR, and file processing.

Safari manages the extension independently, including the **Allow unsigned extensions** setting.

## How it fits together

- `Extension/Resources`: the web extension. `content.js` is the bubble and palette, and `workbench.*` is the file tools and settings page.
- `Extension/SafariWebExtensionHandler.swift`: the sandboxed native side, which handles OCR, date parsing, the clipboard, and file processing.
- `App`: the companion app, which handles Reminders, moving files into class folders, and default apps.
- `Core`: shared Swift logic with tests.

The extension reaches the app through a `thesmallthings://` link. Any website can open such a link, so the app ignores requests without a random token created at build time (`Config/Secrets.xcconfig`, not committed).

Finished files go to `~/Downloads`, unless a class is chosen.

## Limits

- Inside Safari the extension only captures the visible tab, and protected video may capture as black.
- The bubble and palette run in the top page, so text inside embedded frames isn't picked up.
- Default apps apply per file type across the Mac, as macOS has no per-folder setting.
- Form profiles are stored unencrypted, so don't save passwords or card numbers in them.

## Tests

```sh
(cd Core && swift test)
node --test tests/
# After the release build, in a desktop session
./scripts/check-menus.sh
# Native click fixtures on a Mac with Finder running
swiftc App/ClickTarget.swift tests/ClickTargetTests.swift -o build/check-clicks && build/check-clicks
swiftc App/RightClickSection.swift tests/RightClickSectionTests.swift -o build/check-section && build/check-section
```
