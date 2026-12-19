# Advanced input and keymapping

Open the in-game keymapping editor with Command-K. Changes are saved to the current profile and selected layer. The overlay is transparent so controls can be aligned against the game, or a loaded reference screenshot can be used to edit without entering a live match. Screenshot editing uses the in-game framework overlay with a static backdrop; this repository does not add a standalone desktop editor.

Drag the tools title to move it and double-click the title to fold it. The editor-opening and saved banners have been removed.

## Coordinates and existing profiles

Version 3 stores X/Y positions and control diameters as ratios from 0 to 1. A diameter is a fraction of the longest axis of the usable content rectangle. Gesture endpoints, arc control points and pinch radii also use ratios. The usable rectangle excludes the window's safe-area insets. The optional aspect-fit setting centers a rectangle with the profile's reference aspect ratio inside that safe area.

Version-2 X/Y values were already ratios; only their percentage-based sizes need conversion. They are decoded automatically. On the first save, the original plist is retained beside the profile with a .v2-backup suffix. Each encoded transform carries normalized: true to distinguish ratio sizes from legacy percentages. JSON exports declare version 3.0.0. Older PlayCover editors that only understand version 2 must not be used to rewrite these files.

## Profiles and layers

Profiles are separate per-game layouts. A profile contains a Default layer plus named context layers, each with its own controls and gestures. Select or duplicate profiles in the editor and use JSON import/export to exchange them. Imports are validated before being saved and never overwrite an existing profile with the same name.

Select a layer in the floating tools window. A layer hotkey can either toggle that layer or act as a hold modifier. Releasing a hold modifier restores the previously selected layer; nested hold modifiers unwind in order. Switching a profile, layer or window geometry cancels the previous simulated touches before rebuilding actions.

## Buttons, joystick and camera

Click empty canvas space to create a button immediately, then press its input. W offers a WASD joystick or a simple W button. Rapid movement of at least 90 points within 0.3 seconds while awaiting input converts the provisional button to a mouse-look area. The floating tools panel has a **Cancel** button. Escape, backtick, Fn, Control, and Option can be mapped. A mapped key takes priority over the cursor shortcut during gameplay. The palette in the movable tools window also provides buttons, WASD joysticks, mouse-look areas, swipes, pinch gestures and tap chains. Click an already selected button or macro to bind it to LMB. Double-click a control to open its movable settings window and edit its normalized position, size and supported options. Close it with Done. Drag controls on the canvas, resize with the handles, enable the alignment grid and snapping, or use the arrow keys for fine adjustment. Text fields retain normal keyboard entry while focused.

Button trigger modes include Hold, Tap and Toggle. In the first row of the editor toolbar, **Button jitter** applies to mapped buttons and every click in a macro, including Tap burst and Auto-click. Macro clicks use the macro marker’s diameter around the saved click location. On a draggable button, the sampled area is the small inner trigger circle. **None** starts each touch at the center. **Low**, **Medium**, and **High** sample within 25%, 55%, and 100% of the button radius. A draggable button then follows the normal drag behavior. Older profiles can show **Legacy** until you select a level, so their existing individual button settings still work.

**Stick jitter** applies to all joysticks in the profile. **None** keeps the original response. The other levels continuously sample nearby points with varying angles and tilt distances while you hold a direction. Movement alternates between short flicks and slower transitions within the stick radius. Releasing the input ends the touch immediately.

Compound sequences use a gesture mapping. Joystick options include deadzone, linear or exponential response, walk radius, sprint threshold and sprint key. Keyboard diagonals are normalized. For a keyboard joystick, set **Normal radius** to your usual tilt, enter a **Radius modifier key** (default `Lshft` for Left Shift), and set **Held radius (% of normal)** from 50% to 200%. For example, normal radius 1.0 and held radius 50% halves the tilt while Shift is down. The game decides when that tilt counts as walking. Older profiles retain full tilt on the modifier until you set a percentage. Mouse-look options provide separate X/Y sensitivity, acceleration and an edge margin for lifting and re-centering the virtual drag before reaching the content boundary.

A Layer Switcher palette item creates a positioned control, bound to F6 by default, with a named target layer and Toggle/Hold behavior. Its key remains global across layers so a held switch can always return on release. The floating tools window also provides a separate +Layer action.

Mouse-look defaults to no deadzone so small relative movements are preserved; joystick defaults retain a radial deadzone.

To require a key while aiming, double-click a Mouse-Look Aim control, choose **Bind an activation key…**, and press a key such as Z. The editor displays **Mouse · Z** and gameplay hints display **Aim · Z**. Choose **Hold** to aim while Z is down or **Toggle** to start and stop aiming with successive presses. Key-activated drag buttons also offer **Hold** and **Toggle** in **Behavior**. Choose **Use mouse without an activation key** to restore always-on camera input. Controller thumbstick camera bindings remain separate and keep their source name.

To change a keyboard joystick, click one of its four small direction buttons and press the replacement key. The summary follows the configured Up, Left, Down, Right keys, including repeated bindings such as **A A S D**. The same summary is used after saving with Command-K.

Grid and guide snapping captures each axis within 3 points and releases it after 7 points of raw pointer movement. Small movements accumulate while snapped, so continue dragging to pull a control away. Turn **Snap** off for unrestricted placement; the arrow keys still move a selected control by one physical pixel.

Left Option is the default cursor shortcut. To change it for the current profile, click **Cursor hotkey** in the floating tools panel and press the desired key. It switches between relative camera input and normal pointer clicking/scrolling. The default gameplay HUD shortcut is F10, cycling full hints, minimal badges and hidden. Both key assignments can be changed in the profile settings.

## Gestures and testing

Swipe mappings define a start coordinate, endpoint, optional quadratic arc control point, duration and easing. Pinch mappings move two touches in opposite directions around the target coordinate. Timed work is cancelled when its action is invalidated, so a delayed step cannot restart a touch after focus loss or a layer change.

### Build a macro sequence

A macro runs an ordered list of touch actions from one binding. Existing tap chains still load. To create a more detailed sequence:

1. Add **Macro sequence** from the palette and assign its key by selecting the control and pressing the key.
2. Double-click the control to open its inspector. Start with **Start from an example…** if useful: Double tap; Tap → wait → swipe; or Pinch out → wait → pinch in.
3. Click a numbered step to expand it. Choose **Tap / Hold**, **Wait**, **Swipe**, or **Pinch**. **Delay before this step** pauses before that action. **Finger-down time** determines how long a tap stays pressed, so a longer value creates a hold. **Wait** keeps all fingers up. Swipes move between Start and End coordinates; pinches change the distance between two fingers around Center.
4. Use **+ Add a step** to append an action. Use the up/down arrows to reorder it, **Copy** to duplicate it, or **Delete** to remove it. A sequence retains at least one step. There can be up to 128 steps; delays and durations are entered in milliseconds, up to 60,000 per value.
5. Choose **Run once** to finish the sequence after one key press, **Hold key** to cancel immediately when the key is released, or **Toggle** to stop a running sequence with another key press. **Counted repeats** runs 1–64 cycles. **Continuous** repeats until Hold is released or Toggle is pressed again.
6. Choose **Preview selected** to inspect the full sequence without sending touches to the game. Previews use the finite repeat count even when Continuous is selected. Save with Command-K, then try the binding in a safe game menu.

For example, a Tap / Hold at X=0.5, Y=0.5 with 80 ms finger-down time, a 350 ms Wait, and a 300 ms Swipe from (0.5, 0.5) to (0.7, 0.5) presses the center, pauses, then drags right. Steps run sequentially; each touch ends before the next step begins. A pinch uses two simultaneous fingers within its step.

### Repeat taps or toggle the cursor

- **Tap burst** sends a fixed number of taps with an adjustable finger-down time and pause between clicks.
- **Auto-click** is available under **Macro steps → + Add a step**. Set a click interval and hold the binding to keep clicking. Releasing it stops the sequence. Mouse-button bindings, including side buttons, start Auto-click only while the cursor is locked. Keyboard and controller bindings can start it in either cursor mode. Use **Tap burst** for a fixed number of clicks from one press.
- Use **Pause between repeats** in **Playback** to space out full runs independently of the waits between steps.
- Choose **Toggle cursor** from the examples, or set a **Set cursor** block to **Toggle**. A press swaps between pointer and camera input and ends the sequence. Give the macro a binding that differs from the toolbar's global cursor shortcut.

### Use one key to open and close a menu

1. Open the in-game editor, add a named layer such as **Shop**, and set its **Layer cursor** to **Unlocked**. Leave the layer hotkey unset.
2. Select **Default**. Place a **Macro sequence** control over the game's Buy icon and bind it to a free key such as **B**.
3. Double-click the control. Under **Start from an example…**, choose **Open and close a menu → Shop**. The example enables **All layers** and adds four blocks.
4. The first two blocks run **If layer is Default**. They tap Buy then switch to Shop. The last two run **If layer is Shop**. They tap the close icon then switch to Default.
5. For each tap block, use **Pick start on canvas** or enter the normalized **Start X/Y** coordinates. The example starts with the opening tap at the macro's location and the closing tap near the top-right. Position both taps over the actual buttons. To look up the close button's coordinates, open the shop manually before opening the editor, or use a reference screenshot.
6. Save with **Default** selected. Press **B** to open the shop and unlock the pointer. Press it again to close and restore the cursor state from before entering Shop.

Use **Run when** on any block for **Always**, **If layer is…**, or **Unless layer is…**. Conditions use the layer at the start of the sequence. **Switch layer**, **Set cursor**, and **Stop sequence** finish the current sequence, including repeats. A layer switch uses that layer's cursor policy. PlayTools evaluates its own layer state and uses the coordinates you set for game buttons.

Use the editor's test/preview controls to inspect touch trajectories and vectors. Editor preview is visual and must not send touches to a live game. Gameplay touch feedback and profile hints are displayed by a separate pass-through HUD. Window focus loss, minimization, backgrounding, editor transitions and disabling keymapping release active touches.

## Building and verification

See BUILDING.md in this directory for the macOS GitHub Actions build and artifact instructions. Windows checks validate source syntax and project structure; they cannot replace an Apple SDK build or an interactive macOS game test. Confirm the generated framework in CI and test focus changes, cursor switching, layer holds and gestures in a game before using the new layout in a live match.

## macOS integration checks

After the CI build succeeds, test window resizing with and without aspect fit; held layer switches and returns; W+S then release S while continuing to hold W; pointer clicks and menu scrolling with no mouse-look mapping; gesture cancellation during focus loss/minimization; and editor test mode after changing a binding. Confirm all simulated touches end when keymapping is disabled. These integration checks require the game and Apple runtime and have not been executed by the Windows source checks.
