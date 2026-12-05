# PlayTools Plus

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
- **Macro sequences** – Combine taps/holds, waits, swipes and pinches with per-step timing, easing, reordering, examples and finite or continuous repeats.
- **Draggable Controls** – Position and configure controls directly over the game.

### Profiles and Context Layers

Organize your keybindings with separate profiles and layers.

- Create multiple profiles for different games or playstyles.
- Configure a default layer and additional context layers.
- Switch between layers using keyboard shortcuts.
- Use toggle or hold-based layer switching.
- Duplicate profiles and import or export configurations as JSON.

Context layers allow you to have different controls for different situations without having to recreate your entire keymapping setup.

### In-Game Keymapping Editor

Open the keymapping editor with **Command + K**.

The editor provides a visual interface for creating and adjusting controls directly over the game.

Features include:

- Glass-inspired translucent panels, soft highlights and clearer selected controls.
- Drag-and-drop control positioning.
- Resizable controls.
- Alignment grid and snapping that releases naturally as you keep dragging.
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

## Installation

### Download and prepare a build

1. Build this source through **Actions → Build PlayTools → Run workflow**, as described below.
2. Download the successful run's `PlayTools-framework-unsigned-<run number>` artifact.
3. Extract the artifact ZIP, then extract the **inner `PlayTools.framework.zip`**. You should now have a `PlayTools.framework` directory containing `PlayTools` and `PlugIns/AKInterface.bundle`.
4. Quit your game and PlayCover. Back up your PlayCover app and export any existing keymaps.
5. Install the framework using the local development procedure below. This requires an Apple Silicon Mac and Apple's Command Line Tools (`xcode-select --install`). Local source builds require full Xcode and its iOS SDK.

### Install into a local PlayCover app

The unsigned artifact is built for iOS. Convert its binary to Mac Catalyst, arrange the framework as a macOS versioned bundle, and sign it before installing. In Terminal, change the first two paths to match your extracted framework and PlayCover app. The example uses your personal Applications folder.

```bash
set -e
PLAYTOOLS_BUILD="$HOME/Downloads/PlayTools.framework"
PLAYCOVER_APP="$HOME/Applications/PlayCover.app"
test -f "$PLAYTOOLS_BUILD/PlayTools"
test -f "$PLAYTOOLS_BUILD/PlugIns/AKInterface.bundle/Contents/MacOS/AKInterface"
test -d "$PLAYCOVER_APP/Contents/Frameworks"

# Save a complete recoverable copy before changing the app.
PLAYTOOLS_BACKUP="$HOME/Downloads/PlayCover-before-PlayTools-$(date +%Y%m%d-%H%M%S).app"
ditto "$PLAYCOVER_APP" "$PLAYTOOLS_BACKUP"
PLAYTOOLS_STAGE="$(mktemp -d)/PlayTools.framework"
mkdir -p "$PLAYTOOLS_STAGE/Versions/A/Resources"
cp "$PLAYTOOLS_BUILD/PlayTools" "$PLAYTOOLS_STAGE/Versions/A/PlayTools"
cp "$PLAYTOOLS_BUILD/Info.plist" "$PLAYTOOLS_STAGE/Versions/A/Resources/Info.plist"
for item in "$PLAYTOOLS_BUILD"/*.lproj; do
    [ ! -d "$item" ] || ditto "$item" "$PLAYTOOLS_STAGE/Versions/A/Resources/$(basename "$item")"
done
for item in PlugIns Modules Headers; do
    if [ -d "$PLAYTOOLS_BUILD/$item" ]; then
        ditto "$PLAYTOOLS_BUILD/$item" "$PLAYTOOLS_STAGE/Versions/A/$item"
        ln -s "Versions/Current/$item" "$PLAYTOOLS_STAGE/$item"
    fi
done
ln -s A "$PLAYTOOLS_STAGE/Versions/Current"
ln -s Versions/Current/PlayTools "$PLAYTOOLS_STAGE/PlayTools"
ln -s Versions/Current/Resources "$PLAYTOOLS_STAGE/Resources"
chmod +x "$PLAYTOOLS_STAGE/PlayTools" "$PLAYTOOLS_STAGE/PlugIns/AKInterface.bundle/Contents/MacOS/AKInterface"
xcrun vtool -set-build-version maccatalyst 11.0 14.0 -replace     -output "$PLAYTOOLS_STAGE/PlayTools" "$PLAYTOOLS_STAGE/PlayTools"
codesign --force --deep --sign - "$PLAYTOOLS_STAGE"
codesign --verify --deep --strict "$PLAYTOOLS_STAGE"

rm -rf "$PLAYCOVER_APP/Contents/Frameworks/PlayTools.framework"
ditto "$PLAYTOOLS_STAGE" "$PLAYCOVER_APP/Contents/Frameworks/PlayTools.framework"
codesign --force --deep --sign - --options 0 "$PLAYCOVER_APP"
codesign --verify --deep --strict "$PLAYCOVER_APP"
open "$PLAYCOVER_APP"
```

This procedure applies an ad-hoc local signature. The modified app no longer retains its original developer signature. If macOS requests approval, review it in System Settings → Privacy & Security. A PlayCover update may replace the custom framework, requiring installation again.

Launch the game through PlayCover so it refreshes its runtime framework and bridge. If the game has no PlayTools injection, enable it through the game's PlayCover settings. Open the editor with **Command + K** to verify the movable tools window and new input flow. Existing games may need a full quit and relaunch. Restoring the saved app backup and relaunching PlayCover restores the previous bundled runtime.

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

Build artifacts are retained for 14 days.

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

### Experimental display refresh rate override

After building and installing a framework that includes this change, quit the game and set the optional integer `reportedMaximumFPS` to `120` in its PlayCover app settings plist. For Valorant Mobile, run:

```sh
settings="$HOME/Library/Containers/io.playcover.PlayCover/App Settings/com.tencent.tmgp.codev.plist"
plutil -replace reportedMaximumFPS -integer 120 "$settings" ||
  plutil -insert reportedMaximumFPS -integer 120 "$settings"
```

Relaunch the game and check its graphics menu. The override changes what UIKit reports as the display maximum. It cannot guarantee that the game exposes a higher FPS option or renders at that rate. To restore normal reporting, quit the game, run `plutil -remove reportedMaximumFPS "$settings"`, and relaunch. The override is off by default.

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
