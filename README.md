# PlayTools 2.0

**An enhanced PlayTools framework for PlayCover.**

PlayTools 2.0 is a modified version of [PlayTools](https://github.com/PlayCover/PlayTools), designed to expand its input-mapping capabilities and improve the experience of running iOS games on macOS through [PlayCover](https://github.com/PlayCover/PlayCover).

It introduces an expanded keymapping system with customizable controls, multiple profiles, context-sensitive layers, gesture support, and an improved in-game editor.

---

## Features

### Advanced Keymapping

PlayTools 2.0 allows you to translate keyboard, mouse, trackpad, and controller inputs into touchscreen actions.

Supported controls include:

- **Buttons** – Map keyboard keys and other inputs to touchscreen buttons.
- **Joysticks** – Create virtual joysticks with WASD movement.
- **Mouse Look** – Control in-game cameras using mouse movement.
- **Swipes** – Simulate touchscreen swipes with customizable paths.
- **Pinch Gestures** – Simulate two-finger pinch and zoom gestures.
- **Tap Chains** – Execute sequences of touchscreen taps with adjustable delays.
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

- Transparent editing overlay.
- Drag-and-drop control positioning.
- Resizable controls.
- Alignment grid and snapping.
- Fine positioning with arrow keys.
- Floating control inspector.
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

The default cursor toggle is the backtick key.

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

PlayTools is designed to work alongside PlayCover.

It is not a standalone application and does not replace PlayCover.

PlayTools is normally bundled with PlayCover and injected into games during IPA installation. Custom builds of this repository can be integrated into PlayCover using the appropriate framework conversion, installation, and signing process.

For custom framework builds, see [Building PlayTools](docs/BUILDING.md).

**Note:** This repository produces an unsigned ARM64 framework. It is not a ready-to-install macOS application.

---

## Building from Source

PlayTools 2.0 uses Xcode and Swift Package Manager.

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

## Configuration and Compatibility

### Keymapping Profiles

PlayTools 2.0 uses version 3 keymapping profiles.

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

PlayTools 2.0 is based on the original PlayTools project developed for PlayCover.

- [PlayCover](https://github.com/PlayCover/PlayCover)
- [Original PlayTools](https://github.com/PlayCover/PlayTools)

**PlayTools 2.0**

Modified and maintained by [@vhuicatnogr](https://github.com/vhuicatnogr).

---

## License

This project is licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)**.

See [LICENSE](LICENSE) for the full license text.
