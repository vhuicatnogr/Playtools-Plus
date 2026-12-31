# PlayTools Plus

[简体中文](README.zh-Hans.md) · [简体中文快速入门](docs/QUICKSTART.zh-Hans.md)

**[Download PlayTools Plus framework ZIP · Build 59](downloads/PlayTools.framework.zip?raw=true)** · [Installation](#install-the-framework) · [Framework archive](#framework-archive)

**An enhanced PlayTools framework for PlayCover.**

PlayTools Plus is a modified version of [PlayTools](https://github.com/PlayCover/PlayTools), designed to expand its input-mapping capabilities and improve the experience of running iOS games on macOS through [PlayCover](https://github.com/PlayCover/PlayCover).

It introduces an expanded keymapping system with customizable controls, multiple profiles, context-sensitive layers, gesture support, and an improved in-game editor.

---

## Features

### Advanced Keymapping

PlayTools Plus allows you to translate keyboard, mouse, trackpad, and controller inputs into touchscreen actions.

Supported controls include:

- **Buttons** – Map keyboard keys and other inputs to touchscreen buttons.
- **Joysticks** – Create virtual joysticks with WASD movement.
- **Mouse Look** – Control in-game cameras using mouse movement.
- **Swipes** – Simulate touchscreen swipes with customizable paths.
- **Pinch Gestures** – Simulate two-finger pinch and zoom gestures.
- **Macro sequences** – Arrange taps, waits, swipes, pinches, layer switches, and cursor actions. Use layer conditions for one-key open/close sequences. See the [menu macro setup](docs/INPUT_GUIDE.md#use-one-key-to-open-and-close-a-menu).
- **Draggable Controls** – Position and configure controls directly over the game.

### Profiles and Context Layers

Organize your keybindings with separate profiles and layers.

- Create multiple profiles for different games or playstyles.
- Configure a default layer and additional context layers.
- Switch between layers using keyboard shortcuts.
- Choose **Toggle** or **Hold** for each layer hotkey.
- Choose whether entering a layer locks, unlocks, or leaves the cursor as it is. The startup layer is the layer selected when you save.
- Duplicate profiles and import or export configurations as JSON.

Context layers allow you to have different controls for different situations without having to recreate your entire keymapping setup.

### In-Game Keymapping Editor

Open the keymapping editor with **Command + K**.

The editor provides a visual interface for creating and adjusting controls directly over the game.

Features include:

- Compact, movable editing panels.
- Drag-and-drop control positioning.
- Resizable controls.
- Visual alignment guides while dragging. Enable **Grid** and **Snap** separately in the toolbar.
- Undo and redo control moves with **Command + Z** and **Command + Shift + Z**.
- Open **Bindings** to find duplicates in the selected layer and conflicts with global shortcuts.
- Fine positioning with arrow keys.
- Double-click any control to open its movable settings window.
- Movable, foldable tools window for profiles, layers, imports and presets.
- Click empty canvas space to immediately create a button and capture its input.
- Press W during initial binding to choose a WASD joystick or a simple W button.
- Move the mouse rapidly during initial binding to create a mouse-look drag area.
- Editor opening and saving are free of the large legacy banners.
- Screenshot-based layout editing.
- Gesture preview and testing tools.

You can also adjust control positions and sizes using normalized coordinates, helping layouts adapt to different window dimensions.

### Customizable Movement

The joystick system includes several movement options:

- Adjustable deadzones.
- Linear and exponential response curves.
- Custom walk radius.
- Sprint thresholds.
- Configurable sprint modifiers.
- Normalized diagonal movement.

### Mouse and Camera Controls

Mouse-look provides additional customization for games that use touchscreen camera controls.

Options include:

- Independent horizontal and vertical sensitivity.
- Mouse acceleration.
- Adjustable edge margins.
- Cursor switching between camera movement and normal pointer interaction.

Left Option is the default cursor shortcut. To change it for the current profile, click **Cursor hotkey** in the floating tools panel and press the desired key.

### Display and Compatibility

PlayTools retains the original display and compatibility functionality.

This includes:

- Custom display resolutions.
- Aspect-ratio adjustments.
- Custom scale factors.
- Display orientation control.
- Application type configuration.
- Custom Discord activity.
- Device type configuration.
- Jailbreak detection bypasses.
- PlayChain keychain compatibility.
- Introspection Library support.

---

## Disclaimer

Use PlayTools Plus at your own risk. Follow the applicable game or service rules. Using this software may result in account restrictions, suspensions, or bans. To the extent permitted by applicable law, the maintainers disclaim responsibility for those penalties and any resulting losses. See [LICENSE](LICENSE) for the project’s warranty and liability terms.

## Installation

### Install the framework

Download the [PlayTools Plus framework ZIP](downloads/PlayTools.framework.zip?raw=true). Leave the ZIP in Downloads and keep it zipped. Quit PlayCover and any games it launched before installing. Use an Apple Silicon Mac with Xcode Command Line Tools (`xcode-select --install` if needed).

Paste the entire block into Terminal. When it asks for the ZIP, drag the downloaded file into Terminal and press Return, or type its full path. If both PlayCover locations exist, the installer uses your personal Applications folder. Set `PLAYCOVER_APP` in the block if you want to choose a specific copy.

```bash
bash <<'PLAYTOOLS_INSTALL'
set -euo pipefail
fail() { printf '%s\n' "$*" >&2; exit 1; }

PLAYCOVER_APP="$HOME/Applications/PlayCover.app"
if [[ ! -d "$PLAYCOVER_APP" ]]; then
    PLAYCOVER_APP="/Applications/PlayCover.app"
fi
[[ -d "$PLAYCOVER_APP/Contents/Frameworks" ]] || fail "PlayCover.app was not found. Set PLAYCOVER_APP to its full path."
[[ -w "$(dirname "$PLAYCOVER_APP")" ]] || fail "Move PlayCover.app into your personal Applications folder and retry."
if pgrep -x PlayCover >/dev/null; then
    fail "Quit PlayCover and its games, then run the installer again."
fi
xcrun --find vtool >/dev/null || fail "Install Xcode Command Line Tools and retry."

printf 'Full path to the downloaded ZIP: ' >/dev/tty
IFS= read -r archive </dev/tty
# Finder drag and drop into Terminal adds shell escapes to the path.
archive="${archive% }"
archive="${archive//\\ / }"
[[ -f "$archive" ]] || fail "ZIP not found. Paste its full path without quotes."

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto -x -k "$archive" "$stage/download"
if [[ -f "$stage/download/PlayTools.framework.zip" ]]; then
    ditto -x -k "$stage/download/PlayTools.framework.zip" "$stage/download"
fi
source="$stage/download/PlayTools.framework"
[[ -f "$source/PlayTools" && -f "$source/Info.plist" ]] || fail "The ZIP does not contain the unsigned PlayTools framework."
bridge="PlugIns/AKInterface.bundle"
[[ -f "$source/$bridge/Contents/MacOS/AKInterface" ]] || fail "The ZIP is missing the AKInterface bridge."

framework="$stage/PlayTools.framework"
version="$framework/Versions/A"
mkdir -p "$version/Resources"
cp "$source/PlayTools" "$version/PlayTools"
cp "$source/Info.plist" "$version/Resources/Info.plist"
for localization in "$source/"*.lproj; do
    [[ ! -d "$localization" ]] || ditto "$localization" "$version/Resources/$(basename "$localization")"
done
for item in PlugIns Modules Headers; do
    if [[ -d "$source/$item" ]]; then
        ditto "$source/$item" "$version/$item"
        ln -s "Versions/Current/$item" "$framework/$item"
    fi
done
ln -s A "$framework/Versions/Current"
ln -s Versions/Current/PlayTools "$framework/PlayTools"
ln -s Versions/Current/Resources "$framework/Resources"

binary="$version/PlayTools"
chmod +x "$binary" "$version/$bridge/Contents/MacOS/AKInterface"
xcrun vtool -set-build-version maccatalyst 11.0 14.0 -replace -output "$binary" "$binary"
codesign --force --sign - "$framework/$bridge"
codesign --force --sign - "$framework"
codesign --verify --deep --strict "$framework"

staged_app="$stage/PlayCover.app"
ditto "$PLAYCOVER_APP" "$staged_app"
embedded="$staged_app/Contents/Frameworks/PlayTools.framework"
rm -rf "$embedded"
ditto "$framework" "$embedded"
if ! codesign --force --sign - --options 0 "$staged_app" ||
   ! codesign --verify --deep --strict "$staged_app"; then
    codesign --force --deep --sign - --options 0 "$staged_app"
    codesign --verify --deep --strict "$staged_app"
fi

runtime="$HOME/Library/Frameworks/PlayTools.framework"
mkdir -p "$(dirname "$runtime")"
backup=$(mktemp -d "$HOME/Downloads/PlayCover-backup.XXXXXX")
ditto "$PLAYCOVER_APP" "$backup/PlayCover.app"
if [[ -e "$runtime" ]]; then
    ditto "$runtime" "$backup/PlayTools.framework"
fi

replace_bundle() {
    rm -rf "$2" && ditto "$1" "$2"
}

if replace_bundle "$staged_app" "$PLAYCOVER_APP" &&
   replace_bundle "$framework" "$runtime" &&
   codesign --verify --deep --strict "$PLAYCOVER_APP" &&
   codesign --verify --deep --strict "$runtime" &&
   cmp "$embedded/PlayTools" "$PLAYCOVER_APP/Contents/Frameworks/PlayTools.framework/PlayTools" &&
   cmp "$embedded/PlayTools" "$runtime/PlayTools"; then
    printf 'Installed and verified. Backup: %s\n' "$backup"
else
    printf 'Installation failed. Restoring from %s\n' "$backup" >&2
    replace_bundle "$backup/PlayCover.app" "$PLAYCOVER_APP"
    if [[ -d "$backup/PlayTools.framework" ]]; then
        replace_bundle "$backup/PlayTools.framework" "$runtime"
    else
        rm -rf "$runtime"
    fi
    exit 1
fi
PLAYTOOLS_INSTALL
```

Open PlayCover from Finder, launch the game, and press **Command + K**. Open **About** in the editor to check the loaded version and build number. Builds that include a source commit display it there too. Use **Copy diagnostics** if you need to share those details in a bug report. The installer uses an ad-hoc signature for the modified app. If PlayCover is updated later, it may replace the custom framework.

To roll back, quit PlayCover and its games. Replace the app with the copy from the printed backup folder. If that folder contains `PlayTools.framework`, replace the copy in `~/Library/Frameworks` with it too. Otherwise, remove the installed copy from that folder.

For build details, see [Building PlayTools](docs/BUILDING.md).

---

## Building from Source

PlayTools Plus uses Xcode and Swift Package Manager.

### GitHub Actions

The easiest way to build the framework is through GitHub Actions.

1. Fork or clone this repository to your GitHub account.
2. Open the repository's **Actions** tab.
3. Select **Build PlayTools**.
4. Click **Run workflow**.
5. Wait for the workflow to complete successfully.
6. Open the completed workflow run.
7. Download the `PlayTools-framework-unsigned` artifact.
8. Extract `PlayTools.framework.zip`.

The generated framework includes the embedded `AKInterface.bundle`.

The artifact is an unsigned ARM64 Release build. It still requires PlayCover's Mac Catalyst conversion, installation, and signing process.

Build artifacts are retained for 14 days. To distribute a build directly, create a GitHub Release and manually attach the inner `PlayTools.framework.zip` from the successful Actions build.

For detailed instructions, see [BUILDING.md](docs/BUILDING.md).

### Local Development

You can also open `PlayTools.xcodeproj` in Xcode and build the project locally.

The project contains separate targets for the PlayTools framework and its native macOS interface bridge.

---

## Using the new editor

1. Press **Command + K** while the game is open.
2. Click an empty area. A button appears immediately with **Press input** on it.
3. Press a keyboard key, click the left or right mouse button, or press another supported input to bind it. The click that created the button is kept separate from its binding click.
4. Press **W** at this step to choose **WASD joystick** or **Simple W button**.
5. To create a mouse-look drag area, move the mouse rapidly while **Press input** is shown. The provisional button converts at its original position after at least 90 points of movement within 0.3 seconds. Ordinary movement after binding does not create extra areas.
6. Click **Cancel** in the floating tools panel to delete the provisional button. Escape, backtick, Fn, Control, and Option can be bound as inputs. A mapped key takes priority over the cursor shortcut during gameplay. Unbound provisional buttons are excluded when saving.
7. Drag a control to position it. Double-click a button, mouse area, or joystick to open its settings window. Use **Done** to close the window and drag its title to move it.
8. Drag the tools window by its title to uncover any part of the canvas, including the top. Double-click that title to fold or unfold the tools. Its rows scroll horizontally when more tools are available than fit on screen.
9. Use the palette inside the floating tools window for swipes, pinch gestures, macros, layer switchers, and presets. Select a control and press a new key to rebind it. Joystick direction buttons can be bound individually.
10. Press **Command + K** again or choose **Save & close** to save and return to the game. Saving no longer shows a banner.

Double-click settings include position, diameter, trigger behavior, joystick response and deadzone, mouse sensitivity, and gesture options as appropriate to the selected control. Arrow keys still nudge a selected control by one physical pixel. Text fields accept typing normally.

The default gameplay HUD shortcut is **F10**. The gameplay HUD has its own toggle in the floating tools window. Profile and layer settings, reference images, grid and snapping, JSON import/export, and testing remain available there.

## Configuration and Compatibility

### Keymapping Profiles

PlayTools Plus uses version 3 keymapping profiles.

Control positions, sizes, and gesture coordinates use normalized values, allowing layouts to adapt to different screen and window dimensions.

Existing version 2 profiles are migrated automatically when they are saved for the first time. A backup of the original profile is retained with a `.v2-backup` suffix.

**Important:** Older PlayCover editors that only support version 2 profiles should not be used to rewrite version 3 configurations.

### Testing

Building successfully does not guarantee that every game will work correctly.

Some functionality requires testing inside a running game on macOS. In particular, mouse input, simulated touches, gestures, window focus changes, and context-layer switching should be tested before using a configuration in a live match.

---

## Documentation

- [Advanced Input and Keymapping Guide](docs/INPUT_GUIDE.md)
- [Build Instructions](docs/BUILDING.md)

---

## Credits

**Original PlayTools**

PlayTools Plus is based on the original PlayTools project developed for PlayCover.

- [PlayCover](https://github.com/PlayCover/PlayCover)
- [Original PlayTools](https://github.com/PlayCover/PlayTools)

**PlayTools Plus**

Modified and maintained by [@vhuicatnogr](https://github.com/vhuicatnogr).

---

## License

This project is licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)**.

See [LICENSE](LICENSE) for the full license text.

## Framework archive

Older framework ZIPs are available below. The main download above is the current published build.

- [Build 59](https://github.com/vhuicatnogr/Playtools-Plus/raw/c7c9f85ce116bc0101bb42b6857b573509480c27/downloads/PlayTools.framework.zip)
- [Build 56](https://github.com/vhuicatnogr/Playtools-Plus/raw/262d014d76a8fa2109c6b946f67ffb0726095f61/downloads/PlayTools.framework.zip)
- [Build 53](https://github.com/vhuicatnogr/Playtools-Plus/raw/a8f64b649123096cb22ec00bde7bca5da366f505/downloads/PlayTools.framework.zip)
- [Build 49](https://github.com/vhuicatnogr/Playtools-Plus/raw/bed6af5800e4186af731df0fc4fa6cd93e41fd8b/downloads/PlayTools.framework.zip)
- [Build 47](downloads/archive/PlayTools.framework-47.zip?raw=true)
- [Build 44](https://github.com/vhuicatnogr/Playtools-Plus/raw/862286c5e9520ec43b17ea6d69c4106afe237202/downloads/PlayTools.framework.zip)
- [Build 41](https://github.com/vhuicatnogr/Playtools-Plus/raw/cb631109b9c7df8ee0daf7f58fa2000712ee3537/downloads/PlayTools.framework.zip)
- [Build 38](https://github.com/vhuicatnogr/Playtools-Plus/raw/617103896199a01492397457f6c4d540098bfebf/downloads/PlayTools.framework.zip)
- [Build 35](https://github.com/vhuicatnogr/Playtools-Plus/raw/13422cbc8ec651a7f4db1f7b4a78f52155330f1e/downloads/PlayTools.framework.zip)
- [Build 30](downloads/archive/PlayTools.framework-30.zip?raw=true)
- [Build 28](downloads/archive/PlayTools.framework-28.zip?raw=true)
- [Build 24](downloads/archive/PlayTools.framework-24.zip?raw=true)
- [Build 22](downloads/archive/PlayTools.framework-22.zip?raw=true)
- [Build 21](downloads/archive/PlayTools.framework-21.zip?raw=true)
- [Build 20](downloads/archive/PlayTools.framework-20.zip?raw=true)
- [Build 19](downloads/archive/PlayTools.framework-19.zip?raw=true)
- [Build 12](downloads/archive/PlayTools.framework-12.zip?raw=true)
- [Build 9](downloads/archive/PlayTools.framework-9.zip?raw=true)
- [Build 7](downloads/archive/PlayTools.framework-7.zip?raw=true)
