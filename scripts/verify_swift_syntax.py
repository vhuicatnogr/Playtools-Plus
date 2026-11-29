#!/usr/bin/env python3
"""Parse Swift source syntax on Windows without invoking Apple compiler tools."""
from __future__ import annotations
import argparse
from pathlib import Path
import sys


def main():
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    arguments.add_argument("--parser-path", type=Path, help="Optional directory containing parser packages")
    args = arguments.parse_args()
    if args.parser_path:
        sys.path.insert(0, str(args.parser_path))
    try:
        from tree_sitter import Language, Parser
        import tree_sitter_swift
    except ImportError:
        print("Install tree-sitter and tree-sitter-swift in a validation environment.", file=sys.stderr)
        return 2
    parser = Parser(Language(tree_sitter_swift.language()))
    errors = []
    sources = sorted(args.root.rglob("*.swift"))
    for path in sources:
        if any(part in {"build", "Carthage", "Pods", ".git"} for part in path.parts):
            continue
        source = path.read_bytes()
        tree = parser.parse(source)
        pending = [tree.root_node]
        while pending:
            node = pending.pop()
            if node.type == "ERROR" or node.is_missing:
                errors.append(f"{path.relative_to(args.root)}:{node.start_point.row + 1}: "
                              f"Swift syntax error near {source[node.start_byte:node.end_byte][:100]!r}")
            elif node.has_error:
                pending.extend(reversed(node.children))
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"Swift syntax parsed successfully: {len(sources)} source files.")
    print("Syntax parsing does not perform Apple SDK type checking; run the macOS CI build.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
