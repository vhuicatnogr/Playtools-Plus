# Building PlayTools on GitHub Actions

This repository contains the iOS `PlayTools.framework` target and a separate
native macOS `AKInterface.bundle` target. The bridge imports AppKit and must be
compiled with the macOS SDK. The workflow builds it first with `-sdk macosx`,
then builds PlayTools with `-sdk iphoneos`. Both builds share a products directory
so the existing embedding build phase can locate the bridge.

There is no Cartfile in this checkout. The Xcode project uses Swift Package
Manager for SwordRPC and Swift Atomics. Atomics is declared directly because
PlayTools imports it, rather than relying on SwordRPC/NIO transitive exposure.
The workflow resolves those existing package references before building.
No CocoaPods or Carthage bootstrap is required for this checkout.

## Run a build

Push this repository to GitHub and open **Actions > Build PlayTools > Run
workflow**. Pushes and pull requests also trigger the build. After it succeeds,
download `PlayTools-framework-unsigned-<run number>` from the run's artifacts.
It contains `PlayTools.framework.zip`, including the embedded
`PlugIns/AKInterface.bundle`. Artifacts are retained for 14 days.

The framework is an unsigned ARM64 Release build against the iPhone SDK; the
bridge is a universal macOS bundle. Continue using PlayCover's existing
Mac Catalyst conversion, installation and signing process. Artifact upload
confirms compilation and packaging, not game-specific runtime behavior.

The workflow sets `FASTLANE=1` to skip the existing Xcode SwiftLint hook.
The separate SwiftLint workflow continues to handle linting.

## Verify from Windows

With Python 3.9 or newer, run:

```powershell
python scripts/verify_project.py
python -m unittest discover -s scripts/tests -v
python scripts/test_input_models.py --check-only
```

The dependency-free verifier parses the OpenStep project format, rejects
duplicate keys, checks all UUID references, resolves group-relative paths,
checks target source registration, and parses schemes and XML property lists.
For local workflow YAML parsing, install PyYAML in your chosen environment and
run `python scripts/verify_project.py --workflow`. CI also parses YAML using
Ruby's standard parser and checks the project with `plutil`.

Model behavior tests compile the actual Codable and viewport model sources
with a small native Swift harness on macOS CI. `--check-only` checks harness
assembly on Windows without invoking Apple compiler commands. These tests cover
legacy size migration, JSON/plist roundtrips, invalid data rejection and
safe-area/aspect-fit coordinate math. UIKit/AppKit integration and input/UI
behavior still require verification on Apple hardware.

Optional Windows Swift grammar validation (separate from SDK type checking): install tree-sitter and tree-sitter-swift in a validation environment, then run `python scripts/verify_swift_syntax.py`. Use `--parser-path` when the parser packages are installed outside that environment. The native harness also tests the real joystick/mouse response functions and positioned layer-switch options.
