#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

python3 - "$REPO_ROOT" <<'PY'
from __future__ import annotations

import pathlib
import re
import sys
from dataclasses import dataclass

ROOT = pathlib.Path(sys.argv[1]).resolve()
SOURCES_DIR = ROOT / "Sources"
PACKAGE_MANIFEST = ROOT / "Package.swift"
README_FILE = ROOT / "README.md"

REQUIRED_CONFORMANCES = {"Equatable", "Hashable", "Sendable"}
ACCESS_MODIFIERS = {"public", "open", "internal", "private", "fileprivate", "package"}
DECL_MODIFIERS = ACCESS_MODIFIERS | {
    "indirect",
    "nonisolated",
    "final",
    "distributed",
    "consuming",
    "borrowing",
    "mutating",
    "nonmutating",
    "override",
    "static",
    "class",
}
MULTI_CHAR_OPS = (
    "!==",
    "!=",
    "...",
    "..<",
    "===",
    "==",
    "<=",
    ">=",
    "&&",
    "||",
    "->",
    "??",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
    "&=",
    "|=",
    "^=",
)


@dataclass(frozen=True)
class Token:
    kind: str
    text: str
    start: int
    end: int
    line: int


def lex_swift(text: str) -> tuple[list[Token], list[tuple[int, str]]]:
    """Tokenize Swift source, stripping comments and string literal contents while keeping interpolation code."""
    tokens: list[Token] = []
    comments: list[tuple[int, str]] = []
    # Each entry: [hashes, multiline, paren_depth]
    string_stack: list[list[int | bool]] = []

    n = len(text)
    i = 0
    line = 1

    def scan_string(hashes: int, multiline: bool) -> None:
        nonlocal i, line
        start = i
        start_line = line
        closing = ('"""' if multiline else '"') + ("#" * hashes)
        escape = "\\" + ("#" * hashes)
        interp = escape + "("

        while i < n:
            if text.startswith(interp, i):
                i += len(interp)
                string_stack.append([hashes, multiline, 1])
                tokens.append(Token("PUNCT", "(", i - 1, i, line))
                return
            if text.startswith(escape, i):
                i += len(escape)
                if i < n:
                    if text[i] == "\n":
                        line += 1
                    i += 1
                continue
            if text.startswith(closing, i):
                i += len(closing)
                tokens.append(Token("STRING", '""', start, i, start_line))
                return
            if text[i] == "\n":
                line += 1
            i += 1

    while i < n:
        ch = text[i]

        # Whitespace
        if ch in " \t\r\n":
            if ch == "\n":
                line += 1
            i += 1
            continue

        # Line comment
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            start = i
            start_line = line
            i += 2
            while i < n and text[i] != "\n":
                i += 1
            comments.append((start_line, text[start:i]))
            continue

        # Nested block comment
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            start = i
            start_line = line
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    if text[i] == "\n":
                        line += 1
                    i += 1
            comments.append((start_line, text[start:i]))
            continue

        # String literal or raw string literal (#"..."#, #"""..."""#)
        if ch == '"' or ch == "#":
            hashes = 0
            j = i
            while j < n and text[j] == "#":
                hashes += 1
                j += 1
            if j < n and text[j] == '"':
                if text.startswith('"""', j):
                    i = j + 3
                    scan_string(hashes, True)
                else:
                    i = j + 1
                    scan_string(hashes, False)
                continue
            if ch == "#" and hashes == 1 and j < n and (text[j].isalpha() or text[j] == "_"):
                start = i
                k = j
                while k < n and (text[k].isalnum() or text[k] == "_"):
                    k += 1
                tokens.append(Token("DIRECTIVE", text[start:k], start, k, line))
                i = k
                continue

        # Backtick-escaped identifier
        if ch == "`":
            start = i
            k = i + 1
            while k < n and text[k] != "`" and text[k] != "\n":
                k += 1
            if k < n and text[k] == "`":
                k += 1
            tokens.append(Token("IDENT", text[start:k], start, k, line))
            i = k
            continue

        # Closure shorthand argument ($0, $1, ...)
        if ch == "$" and i + 1 < n and text[i + 1].isdigit():
            start = i
            k = i + 1
            while k < n and text[k].isdigit():
                k += 1
            tokens.append(Token("IDENT", text[start:k], start, k, line))
            i = k
            continue

        # Identifier / keyword
        if ch.isalpha() or ch == "_":
            start = i
            k = i + 1
            while k < n and (text[k].isalnum() or text[k] == "_"):
                k += 1
            tokens.append(Token("IDENT", text[start:k], start, k, line))
            i = k
            continue

        # Numeric literal (integer/hex/bin/oct part; dot stays separate so ranges stay intact)
        if ch.isdigit():
            start = i
            k = i + 1
            while k < n and (text[k].isalnum() or text[k] == "_"):
                k += 1
            tokens.append(Token("NUM", text[start:k], start, k, line))
            i = k
            continue

        # Parenthesis tracking inside string interpolations
        if string_stack and ch == "(":
            string_stack[-1][2] = int(string_stack[-1][2]) + 1
            tokens.append(Token("PUNCT", "(", i, i + 1, line))
            i += 1
            continue

        if string_stack and ch == ")":
            string_stack[-1][2] = int(string_stack[-1][2]) - 1
            tokens.append(Token("PUNCT", ")", i, i + 1, line))
            i += 1
            if int(string_stack[-1][2]) == 0:
                hashes, multiline, _ = string_stack.pop()
                scan_string(int(hashes), bool(multiline))
            continue

        # Multi-character operators (must precede single '!')
        matched_op = None
        for op in MULTI_CHAR_OPS:
            if text.startswith(op, i):
                matched_op = op
                break
        if matched_op is not None:
            tokens.append(Token("OP", matched_op, i, i + len(matched_op), line))
            i += len(matched_op)
            continue

        # Single exclamation mark
        if ch == "!":
            tokens.append(Token("BANG", "!", i, i + 1, line))
            i += 1
            continue

        # Single punctuation / operator
        tokens.append(Token("PUNCT", ch, i, i + 1, line))
        i += 1

    return tokens, comments


def strip_outer_parens(expr: str) -> str:
    expr = expr.strip()
    while expr.startswith("(") and expr.endswith(")"):
        depth = 0
        matched_outer = True
        for idx, ch in enumerate(expr):
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0 and idx < len(expr) - 1:
                    matched_outer = False
                    break
        if matched_outer and depth == 0:
            expr = expr[1:-1].strip()
        else:
            break
    return expr


def is_valid_appkit_guard(cond_tokens: list[Token]) -> bool:
    compact = strip_outer_parens("".join(t.text for t in cond_tokens))
    if "||" in compact:
        return False
    clauses = {strip_outer_parens(part) for part in compact.split("&&")}
    return "canImport(AppKit)" in clauses and "!targetEnvironment(macCatalyst)" in clauses


def check_package_manifest(errors: list[str]) -> None:
    if not PACKAGE_MANIFEST.is_file():
        errors.append("Package.swift: missing package manifest")
        return

    text = PACKAGE_MANIFEST.read_text(encoding="utf-8")
    first_line = text.splitlines()[0] if text.splitlines() else ""
    if not re.match(r"^//\s*swift-tools-version:\s*6\.2\s*$", first_line):
        errors.append(
            f"Package.swift:1: expected '// swift-tools-version: 6.2', found {first_line!r}"
        )

    tokens, _ = lex_swift(text)
    for idx in range(len(tokens) - 2):
        if (
            tokens[idx].text == "."
            and tokens[idx + 1].kind == "IDENT"
            and tokens[idx + 1].text == "package"
            and tokens[idx + 2].text == "("
        ):
            errors.append(
                f"Package.swift:{tokens[idx].line}: external package dependency '.package(' is forbidden"
            )


def check_appkit_guards(rel_path: str, tokens: list[Token], errors: list[str]) -> None:
    lines: dict[int, list[Token]] = {}
    for tok in tokens:
        lines.setdefault(tok.line, []).append(tok)

    guard_stack: list[tuple[bool, int]] = []
    for line_no in sorted(lines):
        line_tokens = lines[line_no]
        first = line_tokens[0]
        if first.kind == "DIRECTIVE" and first.text in ("#if", "#elseif", "#else", "#endif"):
            cond = line_tokens[1:]
            mentions_appkit = any(t.kind == "IDENT" and t.text == "AppKit" for t in cond)
            if first.text == "#if":
                valid = is_valid_appkit_guard(cond)
                if mentions_appkit and not valid and not any(g for g, _ in guard_stack):
                    errors.append(
                        f"{rel_path}:{line_no}: AppKit #if condition must use "
                        f"'#if canImport(AppKit) && !targetEnvironment(macCatalyst)'"
                    )
                guard_stack.append((valid, line_no))
            elif first.text == "#elseif":
                if not guard_stack:
                    errors.append(f"{rel_path}:{line_no}: unmatched '#elseif'")
                else:
                    valid = is_valid_appkit_guard(cond)
                    if mentions_appkit and not valid and not any(g for g, _ in guard_stack[:-1]):
                        errors.append(
                            f"{rel_path}:{line_no}: AppKit #elseif condition must use "
                            f"'canImport(AppKit) && !targetEnvironment(macCatalyst)'"
                        )
                    guard_stack[-1] = (valid, line_no)
            elif first.text == "#else":
                if not guard_stack:
                    errors.append(f"{rel_path}:{line_no}: unmatched '#else'")
                else:
                    guard_stack[-1] = (False, line_no)
            elif first.text == "#endif":
                if not guard_stack:
                    errors.append(f"{rel_path}:{line_no}: unmatched '#endif'")
                else:
                    guard_stack.pop()
            continue

        for tok in line_tokens:
            if tok.kind == "IDENT" and tok.text == "AppKit":
                if not any(g for g, _ in guard_stack):
                    errors.append(
                        f"{rel_path}:{line_no}: unguarded reference to 'AppKit'; "
                        f"must be inside '#if canImport(AppKit) && !targetEnvironment(macCatalyst)'"
                    )

    if guard_stack:
        _, open_line = guard_stack[-1]
        errors.append(f"{rel_path}:{open_line}: unclosed '#if' directive")


def check_unsafe_bangs_and_fatal(rel_path: str, tokens: list[Token], errors: list[str]) -> None:
    last_bang_was_postfix = False
    for idx, tok in enumerate(tokens):
        if tok.kind == "IDENT" and tok.text == "fatalError":
            errors.append(f"{rel_path}:{tok.line}: forbidden 'fatalError' in Sources/")
            last_bang_was_postfix = False
            continue

        if tok.kind != "BANG":
            last_bang_was_postfix = False
            continue

        prev = tokens[idx - 1] if idx > 0 else None
        adjacent_prev = prev is not None and prev.end == tok.start

        if adjacent_prev and prev.kind == "IDENT" and prev.text == "try":
            errors.append(f"{rel_path}:{tok.line}: forbidden 'try!' in Sources/")
            last_bang_was_postfix = True
        elif adjacent_prev and prev.kind == "IDENT" and prev.text == "as":
            errors.append(f"{rel_path}:{tok.line}: forbidden 'as!' in Sources/")
            last_bang_was_postfix = True
        elif adjacent_prev and (
            prev.kind in ("IDENT", "STRING")
            or prev.text in (")", "]", ">", "}", "?")
            or (prev.kind == "BANG" and last_bang_was_postfix)
        ):
            errors.append(
                f"{rel_path}:{tok.line}: forbidden force unwrap / implicitly unwrapped optional "
                f"('{prev.text}!') in Sources/"
            )
            last_bang_was_postfix = True
        else:
            last_bang_was_postfix = False


def check_stale_doc_examples(
    rel_path: str,
    raw_text: str,
    comments: list[tuple[int, str]] | None,
    errors: list[str],
) -> None:
    # 1. Non-existent SpringTimingFunction(angularFrequency: ...) initializer anywhere in raw text.
    for match in re.finditer(r"\bSpringTimingFunction\s*\(", raw_text):
        start_pos = match.end()
        depth = 1
        pos = start_pos
        top_level_chars: list[str] = []
        limit = min(len(raw_text), start_pos + 512)
        while pos < limit and depth > 0:
            ch = raw_text[pos]
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif depth == 1:
                top_level_chars.append(ch)
            pos += 1
        top_level_args = "".join(top_level_chars)
        if re.search(r"\bangularFrequency\s*:", top_level_args):
            line_no = raw_text.count("\n", 0, match.start()) + 1
            errors.append(
                f"{rel_path}:{line_no}: stale broken doc example calling non-existent "
                f"'SpringTimingFunction(angularFrequency: ...)'"
            )

    # 2. Broken bare symbol reference 'configuration.deformationResponse' in comments / README.
    broken_sym = re.compile(r"(?<![.\w])configuration\.deformationResponse\b")
    if comments is None:
        for line_no, line_text in enumerate(raw_text.splitlines(), start=1):
            if broken_sym.search(line_text):
                errors.append(
                    f"{rel_path}:{line_no}: stale symbol reference 'configuration.deformationResponse' "
                    f"(use 'config.deformationResponse' on SpringInterpolation)"
                )
    else:
        for start_line, comment_text in comments:
            for offset, line_text in enumerate(comment_text.splitlines()):
                if broken_sym.search(line_text):
                    errors.append(
                        f"{rel_path}:{start_line + offset}: stale symbol reference "
                        f"'configuration.deformationResponse' in comment "
                        f"(use 'config.deformationResponse' on SpringInterpolation)"
                    )


def find_preceding_access_modifiers(tokens: list[Token], kw_idx: int) -> set[str]:
    mods: set[str] = set()
    p = kw_idx - 1
    while p >= 0:
        tok = tokens[p]
        if tok.text == ")":
            depth = 1
            q = p - 1
            while q >= 0 and depth > 0:
                if tokens[q].text == ")":
                    depth += 1
                elif tokens[q].text == "(":
                    depth -= 1
                q -= 1
            if q >= 1 and tokens[q].kind == "IDENT" and tokens[q - 1].text == "@":
                p = q - 2
                continue
            break
        if tok.kind == "IDENT" and p >= 1 and tokens[p - 1].text == "@":
            p -= 2
            continue
        if tok.kind == "IDENT" and tok.text in DECL_MODIFIERS:
            if tok.text in ACCESS_MODIFIERS:
                mods.add(tok.text)
            p -= 1
            continue
        break
    return mods


def parse_type_name(tokens: list[Token], start: int) -> tuple[str | None, int]:
    if start >= len(tokens) or tokens[start].kind != "IDENT":
        return None, start
    parts = [tokens[start].text]
    p = start + 1
    while p + 1 < len(tokens) and tokens[p].text == "." and tokens[p + 1].kind == "IDENT":
        parts.append(tokens[p + 1].text)
        p += 2
    if p < len(tokens) and tokens[p].text == "<":
        depth = 1
        p += 1
        while p < len(tokens) and depth > 0:
            if tokens[p].text == "<":
                depth += 1
            elif tokens[p].text == ">":
                depth -= 1
            p += 1
    return ".".join(parts), p


def parse_conformances(tokens: list[Token], start: int) -> tuple[set[str], bool, int]:
    """Parse ': Proto1, Proto2 [where ...] {' starting at `start`. Returns (conformances, is_conditional, brace_idx)."""
    conformances: set[str] = set()
    is_conditional = False
    p = start
    if p < len(tokens) and tokens[p].text == ":":
        p += 1
        item_tokens: list[Token] = []
        angle = paren = bracket = 0

        def flush_item(items: list[Token]) -> None:
            if not items:
                return
            if any(t.text == "@" for t in items):
                return
            if items[0].text == "~":
                return
            if all(t.kind == "IDENT" or t.text == "." for t in items) and items[-1].kind == "IDENT":
                conformances.add(items[-1].text)

        while p < len(tokens):
            t = tokens[p]
            if angle == 0 and paren == 0 and bracket == 0:
                if t.text == "{":
                    flush_item(item_tokens)
                    return conformances, is_conditional, p
                if t.kind == "IDENT" and t.text == "where":
                    flush_item(item_tokens)
                    is_conditional = True
                    p += 1
                    break
                if t.text == ",":
                    flush_item(item_tokens)
                    item_tokens = []
                    p += 1
                    continue
            if t.text == "<":
                angle += 1
            elif t.text == ">":
                angle = max(0, angle - 1)
            elif t.text == "(":
                paren += 1
            elif t.text == ")":
                paren = max(0, paren - 1)
            elif t.text == "[":
                bracket += 1
            elif t.text == "]":
                bracket = max(0, bracket - 1)
            item_tokens.append(t)
            p += 1

    while p < len(tokens) and tokens[p].text != "{":
        if tokens[p].kind == "IDENT" and tokens[p].text == "where":
            is_conditional = True
        p += 1
    return conformances, is_conditional, p


def collect_struct_conformances(
    rel_path: str,
    tokens: list[Token],
    public_structs: dict[str, tuple[str, int, set[str]]],
    extension_conformances: dict[str, set[str]],
) -> None:
    brace_stack: list[tuple[str, str | None]] = []
    pending_braces: dict[int, tuple[str, str | None]] = {}

    def current_prefix() -> str:
        segs = [seg for _, seg in brace_stack if seg]
        return ".".join(segs)

    for idx, tok in enumerate(tokens):
        if tok.text == "{":
            brace_stack.append(pending_braces.pop(idx, ("other", None)))
            continue
        if tok.text == "}":
            if brace_stack:
                brace_stack.pop()
            continue

        if tok.kind != "IDENT":
            continue
        if idx > 0 and tokens[idx - 1].text == ".":
            continue

        if tok.text == "struct":
            name, after_name = parse_type_name(tokens, idx + 1)
            if not name:
                continue
            access_mods = find_preceding_access_modifiers(tokens, idx)
            conformances, _, brace_idx = parse_conformances(tokens, after_name)
            in_public_ext = bool(brace_stack) and brace_stack[-1][0] == "public_extension"
            explicit_non_public = bool(access_mods & {"internal", "private", "fileprivate", "package"})
            is_public = ("public" in access_mods) or (in_public_ext and not explicit_non_public)
            prefix = current_prefix()
            full_name = f"{prefix}.{name}" if prefix else name
            if is_public:
                existing = public_structs.get(full_name)
                if existing is None:
                    public_structs[full_name] = (rel_path, tok.line, set(conformances))
                else:
                    existing[2].update(conformances)
            if brace_idx < len(tokens):
                pending_braces[brace_idx] = ("type", name)

        elif tok.text in ("enum", "actor") or (
            tok.text == "class"
            and idx + 1 < len(tokens)
            and tokens[idx + 1].kind == "IDENT"
            and tokens[idx + 1].text not in ("func", "var", "let", "subscript")
        ):
            name, after_name = parse_type_name(tokens, idx + 1)
            if not name:
                continue
            _, _, brace_idx = parse_conformances(tokens, after_name)
            if brace_idx < len(tokens):
                pending_braces[brace_idx] = ("type", name)

        elif tok.text == "extension":
            ext_name, after_name = parse_type_name(tokens, idx + 1)
            if not ext_name:
                continue
            access_mods = find_preceding_access_modifiers(tokens, idx)
            conformances, is_conditional, brace_idx = parse_conformances(tokens, after_name)
            if conformances and not is_conditional:
                extension_conformances.setdefault(ext_name, set()).update(conformances)
            if brace_idx < len(tokens):
                kind = "public_extension" if "public" in access_mods else "type"
                pending_braces[brace_idx] = (kind, ext_name)


def check_nan_unsafe_clamps_and_duplication(rel_path: str, tokens: list[Token], errors: list[str]) -> None:
    # Build line-preserving token-only text (comments and string contents already stripped by lex_swift).
    by_line: dict[int, list[str]] = {}
    for tok in tokens:
        by_line.setdefault(tok.line, []).append(tok.text)

    inline_unit_clamp_lines: list[int] = []
    # Match expressions with a non-literal first argument inside inner max/min:
    # - min(max(<non-numeric-expr>, 0), 1)
    # - max(min(<non-numeric-expr>, 1), 0)
    unsafe_min_max = re.compile(r"\bmin\s*\(\s*max\s*\(\s*(?!0(?:\.0)?\b)[^,)]+,\s*0(?:\.0)?\s*\)")
    unsafe_max_min = re.compile(r"\bmax\s*\(\s*min\s*\(\s*(?!1(?:\.0)?\b)[^,)]+,\s*1(?:\.0)?\s*\)")
    inline_unit = re.compile(r"\bmax\s*\(\s*0(?:\.0)?\s*,\s*min\s*\(\s*1(?:\.0)?\s*,")

    for line_no in sorted(by_line):
        code_line = " ".join(by_line[line_no])
        if unsafe_min_max.search(code_line):
            errors.append(
                f"{rel_path}:{line_no}: NaN-unsafe clamp 'min(max(x, 0), 1)'; use shared clampUnit helper 'max(0, min(1, x))'"
            )
        if unsafe_max_min.search(code_line):
            errors.append(
                f"{rel_path}:{line_no}: NaN-unsafe clamp 'max(min(x, 1), 0)'; use shared clampUnit helper 'max(0, min(1, x))'"
            )
        if inline_unit.search(code_line):
            inline_unit_clamp_lines.append(line_no)

    if len(inline_unit_clamp_lines) > 1:
        errors.append(
            f"{rel_path}:{inline_unit_clamp_lines[1]}: duplicated inline unit clamp 'max(0, min(1, ...))'; "
            "reuse the shared clampUnit helper to prevent NaN-handling drift"
        )


def check_readme_and_pruned_prose(errors: list[str]) -> None:
    if README_FILE.is_file():
        readme_text = README_FILE.read_text(encoding="utf-8")
        check_stale_doc_examples("README.md", readme_text, None, errors)
        if re.search(r"all rights reserved", readme_text, flags=re.IGNORECASE):
            errors.append(
                "README.md: contradictory 'All Rights Reserved' notice alongside MIT LICENSE"
            )


def main() -> int:
    errors: list[str] = []

    check_package_manifest(errors)

    swift_files = sorted(SOURCES_DIR.rglob("*.swift")) if SOURCES_DIR.is_dir() else []
    if not swift_files:
        errors.append("Sources/: no Swift files found")

    public_structs: dict[str, tuple[str, int, set[str]]] = {}
    extension_conformances: dict[str, set[str]] = {}

    for path in swift_files:
        rel_path = path.relative_to(ROOT).as_posix()
        raw_text = path.read_text(encoding="utf-8")
        tokens, comments = lex_swift(raw_text)

        check_appkit_guards(rel_path, tokens, errors)
        check_unsafe_bangs_and_fatal(rel_path, tokens, errors)
        check_stale_doc_examples(rel_path, raw_text, comments, errors)
        check_nan_unsafe_clamps_and_duplication(rel_path, tokens, errors)
        collect_struct_conformances(rel_path, tokens, public_structs, extension_conformances)

    if not public_structs:
        errors.append("Sources/: no public structs discovered for conformance check")
    else:
        for full_name, (rel_path, line_no, conformances) in sorted(public_structs.items()):
            total = conformances | extension_conformances.get(full_name, set())
            missing = sorted(REQUIRED_CONFORMANCES - total)
            if missing:
                errors.append(
                    f"{rel_path}:{line_no}: public struct '{full_name}' missing required "
                    f"conformance(s): {', '.join(missing)}"
                )

    check_readme_and_pruned_prose(errors)

    if errors:
        for err in errors:
            print(f"[lint] ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"[lint] Static checks passed ({len(swift_files)} source files, "
        f"{len(public_structs)} public structs verified)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
PY

if command -v swiftformat >/dev/null 2>&1; then
    swiftformat --swift-version 6.2 --lint Package.swift Sources Example Tests
else
    echo "[lint] swiftformat not found on PATH; skipping format check." >&2
fi
