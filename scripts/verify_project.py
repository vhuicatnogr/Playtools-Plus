#!/usr/bin/env python3
"""Check Xcode UUIDs, source paths and target registration without Apple tools."""
from __future__ import annotations
import argparse
from collections import Counter
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


class ProjectError(ValueError):
    pass


class OpenStepParser:
    """Parse actual OpenStep dictionaries, arrays and strings, including comments."""
    def __init__(self, source):
        self.source, self.offset = source, 0

    def fail(self, message):
        line = self.source.count("\n", 0, self.offset) + 1
        raise ProjectError(f"project.pbxproj:{line}: {message}")

    def skip(self):
        while self.offset < len(self.source):
            if self.source[self.offset].isspace():
                self.offset += 1
            elif self.source.startswith("//", self.offset):
                end = self.source.find("\n", self.offset)
                self.offset = len(self.source) if end < 0 else end + 1
            elif self.source.startswith("/*", self.offset):
                end = self.source.find("*/", self.offset + 2)
                if end < 0:
                    self.fail("unterminated comment")
                self.offset = end + 2
            else:
                return

    def take(self, expected):
        self.skip()
        if not self.source.startswith(expected, self.offset):
            self.fail(f"expected {expected!r}")
        self.offset += len(expected)

    def scalar(self):
        self.skip()
        if self.offset >= len(self.source):
            self.fail("unexpected end of file")
        if self.source[self.offset] == '"':
            self.offset += 1
            result = []
            while self.offset < len(self.source):
                char = self.source[self.offset]
                self.offset += 1
                if char == '"':
                    return "".join(result)
                if char == "\\":
                    if self.offset >= len(self.source):
                        self.fail("unterminated escape")
                    char = self.source[self.offset]
                    self.offset += 1
                    char = {"n": "\n", "r": "\r", "t": "\t"}.get(char, char)
                result.append(char)
            self.fail("unterminated string")
        start = self.offset
        while self.offset < len(self.source):
            char = self.source[self.offset]
            if char.isspace() or char in '{}()=;,"':
                break
            self.offset += 1
        if start == self.offset:
            self.fail("expected a scalar")
        return self.source[start:self.offset]

    def value(self):
        self.skip()
        if self.offset >= len(self.source):
            self.fail("missing value")
        char = self.source[self.offset]
        if char == "{":
            self.offset += 1
            result = {}
            while True:
                self.skip()
                if self.source.startswith("}", self.offset):
                    self.offset += 1
                    return result
                key = self.scalar()
                if key in result:
                    self.fail(f"duplicate key {key}")
                self.take("=")
                result[key] = self.value()
                self.take(";")
        if char == "(":
            self.offset += 1
            result = []
            while True:
                self.skip()
                if self.source.startswith(")", self.offset):
                    self.offset += 1
                    return result
                result.append(self.value())
                self.skip()
                if not self.source.startswith(")", self.offset):
                    self.take(",")
        return self.scalar()

    def parse(self):
        result = self.value()
        self.skip()
        if self.offset != len(self.source):
            self.fail("trailing content")
        if not isinstance(result, dict):
            self.fail("root must be a dictionary")
        return result


def scalar_values(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from scalar_values(child)
    elif isinstance(value, list):
        for child in value:
            yield from scalar_values(child)
    else:
        yield value


def verify_project(root):
    project = root / "PlayTools.xcodeproj" / "project.pbxproj"
    parsed = OpenStepParser(project.read_text(encoding="utf-8-sig")).parse()
    objects = parsed.get("objects", {})
    if not objects:
        raise ProjectError("no Xcode objects found")
    errors = []
    for identifier in objects:
        if not re.fullmatch(r"[0-9A-F]{24}", identifier):
            errors.append(f"invalid Xcode UUID: {identifier}")
    for value in scalar_values(parsed):
        if isinstance(value, str) and re.fullmatch(r"[0-9A-F]{24}", value) and value not in objects:
            errors.append(f"undefined UUID: {value}")
    if errors:
        raise ProjectError("\n".join(sorted(set(errors))))
    main = objects[parsed["rootObject"]]["mainGroup"]
    paths = {}

    def walk(identifier, parent, ancestors):
        if identifier in ancestors:
            errors.append(f"cyclic Xcode group: {identifier}")
            return
        obj = objects[identifier]
        tree, relative = obj.get("sourceTree", "<group>"), obj.get("path", "")
        if tree in ("SDKROOT", "BUILT_PRODUCTS_DIR", "DEVELOPER_DIR"):
            return
        path = (root if tree == "SOURCE_ROOT" else parent) / relative
        if obj["isa"] == "PBXFileReference":
            paths[identifier] = path
            if relative and "$" not in relative and not path.exists():
                errors.append(f"missing referenced file: {path.relative_to(root)}")
        for child in obj.get("children", []):
            walk(child, path, ancestors | {identifier})

    walk(main, root, set())
    targets = {o["name"]: o for o in objects.values() if o.get("isa") == "PBXNativeTarget"}
    for name in ("PlayTools", "AKInterface"):
        if name not in targets:
            errors.append(f"missing target: {name}")
    if errors:
        raise ProjectError("\n".join(errors))
    sources = {}
    for name, target in targets.items():
        entries = []
        for phase_id in target["buildPhases"]:
            phase = objects[phase_id]
            if phase["isa"] == "PBXSourcesBuildPhase":
                entries += [objects[build]["fileRef"] for build in phase["files"]]
        duplicate = [key for key, count in Counter(entries).items() if count > 1]
        if duplicate:
            errors.append(f"duplicate source entries in {name}: {duplicate}")
        sources[name] = {paths.get(identifier) for identifier in entries}
    for path in (root / "PlayTools").rglob("*"):
        if path.suffix in (".swift", ".m", ".mm", ".c") and path not in sources["PlayTools"]:
            errors.append(f"source not registered in PlayTools target: {path.relative_to(root)}")
    for scheme in (root / "PlayTools.xcodeproj" / "xcshareddata" / "xcschemes").glob("*.xcscheme"):
        for reference in ET.parse(scheme).iter("BuildableReference"):
            identifier = reference.attrib["BlueprintIdentifier"]
            if identifier not in objects or objects[identifier].get("isa") != "PBXNativeTarget":
                errors.append(f"invalid target UUID in scheme {scheme.name}: {identifier}")
    for plist in (root / "PlayTools").rglob("*.plist"):
        ET.parse(plist)
    if errors:
        raise ProjectError("\n".join(errors))
    return [f"Parsed {len(objects)} objects; all UUID references resolve.",
            f"Verified {len(paths)} local file references and shared scheme targets.",
            f"PlayTools: {len(sources['PlayTools'])} registered sources; AKInterface: {len(sources['AKInterface'])}."]


def verify_workflow(root):
    try:
        import yaml
    except ImportError as error:
        raise ProjectError("--workflow needs PyYAML; CI also checks YAML with Ruby stdlib") from error
    workflow = yaml.safe_load((root / ".github/workflows/build-playtools.yml").read_text(encoding="utf-8"))
    build = workflow.get("jobs", {}).get("build", {})
    if build.get("runs-on") != "macos-latest":
        raise ProjectError("framework job must run on macos-latest")
    steps = build.get("steps", [])
    uploads = [step for step in steps if step.get("uses") == "actions/upload-artifact@v4"]
    if len(uploads) != 1 or uploads[0].get("with", {}).get("if-no-files-found") != "error":
        raise ProjectError("missing strict upload-artifact@v4 step")
    commands = "\n".join(step.get("run", "") for step in steps)
    for required in ("-target AKInterface", "-sdk macosx", "-target PlayTools", "-sdk iphoneos",
                     "CODE_SIGNING_ALLOWED=NO", "-resolvePackageDependencies", "ditto -c -k"):
        if required not in commands:
            raise ProjectError(f"workflow lacks required build operation: {required}")
    print("Workflow YAML parsed; platform/signing/dependency/artifact checks passed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--workflow", action="store_true")
    args = parser.parse_args()
    try:
        for message in verify_project(args.root.resolve()):
            print(message)
        if args.workflow:
            verify_workflow(args.root.resolve())
    except (ProjectError, KeyError, ET.ParseError) as error:
        print(f"Verification failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
