"""Compile the actual per-axis snapping helper on the macOS CI runner."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class EditorSnapAxisTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin", "native Swift snapping test runs on macOS CI")
    def test_acquire_release_and_cumulative_motion(self):
        root = Path(__file__).resolve().parents[2]
        source = (root / "PlayTools/Editor/Views/EditorView.swift").read_text(encoding="utf-8-sig")
        start = source.index("struct EditorSnapAxis {")
        end = source.index("final class EditorView:", start)
        helper = source[start:end]
        harness = r'''
import Foundation

func expect(_ result: Bool, _ message: String) {
    guard result else { fatalError(message) }
}
func close(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) < 0.0001 }

var axis = EditorSnapAxis()
expect(close(axis.resolve(98, candidates: [100], enabled: true), 100), "acquire nearby guide")
expect(close(axis.resolve(105, candidates: [100], enabled: true), 100), "hold inside release radius")
expect(close(axis.resolve(107.1, candidates: [100], enabled: true), 107.1), "release beyond seven points")
expect(axis.anchor == nil, "release clears held guide")
expect(close(axis.resolve(108, candidates: [100], enabled: true), 108), "continue moving after release")
expect(close(axis.resolve(122, candidates: [100, 124], enabled: true), 124), "acquire a different guide")
expect(close(axis.resolve(126, candidates: [124], enabled: false), 126), "disable snapping mid-drag")
expect(axis.anchor == nil, "disabling clears held guide")

var slow = EditorSnapAxis()
var result: CGFloat = 0
for step in 1...16 {
    result = slow.resolve(CGFloat(step) / 2, candidates: [0, 24], enabled: true)
}
expect(close(result, 8), "sub-threshold pointer movement accumulates until it escapes")

var removed = EditorSnapAxis()
_ = removed.resolve(100, candidates: [100], enabled: true)
expect(close(removed.resolve(101, candidates: [], enabled: true), 101), "removed guide cannot hold a control")
expect(removed.anchor == nil, "removed guide clears state")

var crossing = EditorSnapAxis()
_ = crossing.resolve(100, candidates: [100, 110], enabled: true)
expect(close(crossing.resolve(108, candidates: [100, 110], enabled: true), 108), "release event does not instantly relock")
expect(close(crossing.resolve(108.1, candidates: [100, 110], enabled: true), 110), "next event can acquire nearby new guide")

var horizontal = EditorSnapAxis()
var vertical = EditorSnapAxis()
_ = horizontal.resolve(1, candidates: [0], enabled: true)
_ = vertical.resolve(99, candidates: [100], enabled: true)
_ = horizontal.resolve(9, candidates: [0], enabled: true)
expect(horizontal.anchor == nil && vertical.anchor == 100, "axes release independently")
print("EditorSnapAxis behavior checks passed")
'''
        with tempfile.TemporaryDirectory(prefix="playtools-snap-") as directory:
            folder = Path(directory)
            swift = folder / "main.swift"
            swift.write_text("import Foundation\n" + helper + harness, encoding="utf-8")
            binary = folder / "snap-tests"
            subprocess.run(["xcrun", "swiftc", "-swift-version", "5", str(swift), "-o", str(binary)], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == "__main__":
    unittest.main()
