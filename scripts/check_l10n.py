#!/usr/bin/env python3
"""Contrôle des traductions : compare les clés L("…") des sources aux Localizable.strings.

Échoue (code 1) si une traduction oublie une clé, en garde une qui n'est plus utilisée, ou
n'a pas les mêmes spécificateurs de format que sa clé. Le français n'est pas contrôlé : il est
la clé elle-même.
"""

import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources"
RESOURCES = ROOT / "Resources"
SOURCE_LANGUAGE = "fr"

STRING = r'"((?:[^"\\\n]|\\.)*)"'
# Le lookbehind écarte URL("…"), NSLocalizedString("…") et tout appel de méthode `.L(`.
CALL = re.compile(r"(?<![\w.])L\(\s*" + STRING)
DYNAMIC_CALL = re.compile(r'(?<![\w.])L\(\s*[^"\s]')
# Un littéral nu passé à SwiftUI serait affiché tel quel, hors de portée du contrôle.
BARE_LITERAL = re.compile(
    r"(?:\b(?:Text|Button|Menu|Label|Toggle|Picker|Section)\(|\.help\(|\.accessibilityLabel\()\s*"
    r'"(?:[^"\\\n]|\\.)*[^\W\d_]')
ENTRY = re.compile(STRING + r"\s*=\s*" + STRING + r"\s*;")
COMMENT = re.compile(r"/\*.*?\*/|^\s*//[^\n]*", re.S | re.M)
SPECIFIER = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@dDiuUxXoOfFeEgGaAcCsSp%]")
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\", "'": "'", "0": "\0"}


def unescape(text):
    return re.sub(r"\\(.)", lambda m: ESCAPES.get(m.group(1), m.group(0)), text)


def source_keys():
    keys, errors = {}, []
    for path in sorted(SOURCES.glob("*.swift")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            where = f"{path.relative_to(ROOT)}:{number}"
            if path.name != "Localization.swift" and DYNAMIC_CALL.search(line):
                errors.append(f"{where} : L(…) sans littéral, clé invérifiable")
            if BARE_LITERAL.search(line):
                errors.append(f"{where} : littéral affiché sans L(…)")
            for match in CALL.finditer(line):
                if "\\(" in match.group(1):
                    errors.append(f"{where} : interpolation dans une clé, utiliser %@ / %d")
                keys.setdefault(unescape(match.group(1)), where)
    return keys, errors


def read_strings(path):
    """Rend ({clé: traduction}, erreurs). Tout ce qui n'est ni commentaire ni entrée est une erreur."""
    text = COMMENT.sub("", path.read_text(encoding="utf-8"))
    entries, errors = {}, []
    for match in ENTRY.finditer(text):
        key = unescape(match.group(1))
        if key in entries:
            errors.append(f"clé en double : {key!r}")
        entries[key] = unescape(match.group(2))
    leftover = ENTRY.sub("", text).strip()
    if leftover:
        errors.append(f"contenu illisible (« ; » manquant ?) : {leftover.splitlines()[0][:60]!r}")
    return entries, errors


def lint(path):
    result = subprocess.run(["plutil", "-lint", str(path)], capture_output=True, text=True)
    return [] if result.returncode == 0 else [(result.stdout + result.stderr).strip()]


def main():
    keys, errors = source_keys()
    report = [("Sources", errors)] if errors else []

    tables = sorted(RESOURCES.glob("*.lproj/Localizable.strings"))
    for path in sorted(RESOURCES.glob("*.lproj/*.strings")):
        problems = lint(path)
        if problems:
            report.append((str(path.relative_to(ROOT)), problems))

    translated = 0
    for path in tables:
        if path.parent.stem == SOURCE_LANGUAGE:
            continue
        translated += 1
        entries, problems = read_strings(path)
        problems += [f"clé absente : {key!r} ({keys[key]})" for key in keys if key not in entries]
        problems += [f"clé inutilisée : {key!r}" for key in entries if key not in keys]
        for key, value in entries.items():
            if key in keys and Counter(SPECIFIER.findall(key)) != Counter(SPECIFIER.findall(value)):
                problems.append(f"spécificateurs différents : {key!r} → {value!r}")
        if problems:
            report.append((str(path.relative_to(ROOT)), problems))

    for title, problems in report:
        print(f"{title} :")
        for problem in problems:
            print(f"  - {problem}")

    count = sum(len(problems) for _, problems in report)
    print(f"{len(keys)} clés, {translated} traduction(s), {count} erreur(s)")
    return 1 if count else 0


if __name__ == "__main__":
    sys.exit(main())
