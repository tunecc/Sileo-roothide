#!/usr/bin/env python3
"""Validate CHANGELOG.md and extract one version for GitHub Release notes.

The project keeps a bilingual changelog in the Keep a Changelog layout. Each
version lists its Chinese categories and entries first, then the matching
English categories and entries below. Extracted release notes insert a
Markdown horizontal rule between those two language blocks; CHANGELOG.md
itself stays free of separators. `--check` is also called by
build_packages.sh before any package scheme is built, so a release cannot ship
without an entry for the current MARKETING_VERSION.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ZH_CATEGORIES = ("新增", "变更", "弃用", "移除", "修复", "安全")
EN_CATEGORIES = ("Added", "Changed", "Deprecated", "Removed", "Fixed", "Security")
ZH_TO_EN = dict(zip(ZH_CATEGORIES, EN_CATEGORIES))

VERSION_RE = re.compile(r"^## \[([^\]]+)\](?: - (\d{4}-\d{2}-\d{2}))?\s*$")
CATEGORY_RE = re.compile(r"^### (.+?)\s*$")
ENTRY_RE = re.compile(r"^- (.+)$")
VERSION_LINK_RE = re.compile(r"^\[([^\]]+)\]:\s*\S+")
BR_RE = re.compile(r"<br\s*/?>", re.IGNORECASE)
MARKETING_VERSION_RE = re.compile(r"MARKETING_VERSION\s*=\s*([^;]+);")


class ChangelogError(Exception):
    """A user-actionable problem with CHANGELOG.md or its version source."""


@dataclass
class CategoryBlock:
    name: str
    language: str
    heading_line: int
    entries: list[tuple[int, str]] = field(default_factory=list)


@dataclass
class VersionSection:
    version: str
    date: str | None
    heading_line: int
    body: list[str] = field(default_factory=list)
    blocks: list[CategoryBlock] = field(default_factory=list)


@dataclass
class Changelog:
    path: Path
    versions: list[VersionSection]
    links: set[str]

    def by_version(self, version: str) -> VersionSection | None:
        for section in self.versions:
            if section.version == version:
                return section
        return None


def version_key(version: str) -> tuple[int, ...]:
    numbers = tuple(int(part) for part in re.findall(r"\d+", version))
    return numbers or (0,)


def validate_entry(path: Path, line_number: int, version: str, line: str) -> None:
    if BR_RE.search(line):
        raise ChangelogError(
            f"{path}:{line_number}: entry in [{version}] must not use <br>; "
            "list Chinese entries first, then English entries in separate categories"
        )


def finish_block(path: Path, section: VersionSection, block: CategoryBlock | None) -> None:
    if block is not None and not block.entries:
        raise ChangelogError(
            f"{path}:{block.heading_line}: category {block.name!r} in "
            f"[{section.version}] is empty; remove it"
        )


def parse_changelog(path: Path) -> Changelog:
    if not path.is_file():
        raise ChangelogError(f"{path} does not exist")

    try:
        text = path.read_text(encoding="utf-8-sig")
    except OSError as exc:
        raise ChangelogError(f"cannot read {path}: {exc}") from exc

    lines = text.splitlines()
    sections: list[VersionSection] = []
    links: set[str] = set()
    current: VersionSection | None = None
    current_block: CategoryBlock | None = None

    for number, line in enumerate(lines, start=1):
        link_match = VERSION_LINK_RE.match(line)
        if link_match:
            if current is not None:
                finish_block(path, current, current_block)
            links.add(link_match.group(1))
            current = None
            current_block = None
            continue

        match = VERSION_RE.match(line)
        if match:
            if current is not None:
                finish_block(path, current, current_block)
            version = match.group(1).strip()
            date = match.group(2)
            if any(section.version == version for section in sections):
                raise ChangelogError(f"{path}:{number}: duplicate version section [{version}]")
            current = VersionSection(version=version, date=date, heading_line=number)
            sections.append(current)
            current_block = None
            continue

        if line.startswith("## ["):
            raise ChangelogError(
                f"{path}:{number}: malformed version heading {line!r}; expected "
                "'## [<version>] - YYYY-MM-DD' or '## [Unreleased]'"
            )

        if current is None:
            continue

        if line.startswith("## "):
            finish_block(path, current, current_block)
            current = None
            current_block = None
            continue

        current.body.append(line)

        category_match = CATEGORY_RE.match(line)
        if category_match:
            finish_block(path, current, current_block)
            name = category_match.group(1).strip()
            if name in ZH_CATEGORIES:
                language = "zh"
            elif name in EN_CATEGORIES:
                language = "en"
            else:
                raise ChangelogError(
                    f"{path}:{number}: unknown category {name!r} in [{current.version}]; "
                    f"allowed Chinese: {', '.join(ZH_CATEGORIES)}; "
                    f"allowed English: {', '.join(EN_CATEGORIES)}"
                )
            if language == "zh" and any(block.language == "en" for block in current.blocks):
                raise ChangelogError(
                    f"{path}:{number}: Chinese category {name!r} in [{current.version}] "
                    "must come before the English categories"
                )
            if any(
                block.name == name and block.language == language
                for block in current.blocks
            ):
                raise ChangelogError(
                    f"{path}:{number}: duplicate category {name!r} in [{current.version}]"
                )
            current_block = CategoryBlock(
                name=name, language=language, heading_line=number
            )
            current.blocks.append(current_block)
            continue

        entry_match = ENTRY_RE.match(line)
        if entry_match:
            if current_block is None:
                raise ChangelogError(
                    f"{path}:{number}: entry outside a category in [{current.version}]"
                )
            validate_entry(path, number, current.version, line)
            current_block.entries.append((number, line))

    if current is not None:
        finish_block(path, current, current_block)

    if not sections:
        raise ChangelogError(f"{path}: no version sections found")
    if sections[0].version != "Unreleased":
        raise ChangelogError(f"{path}: the first section must be '## [Unreleased]'")
    if "Unreleased" not in links:
        raise ChangelogError(f"{path}: missing link definition for [Unreleased]")

    for section in sections:
        if section.version == "Unreleased":
            if section.date is not None:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: [Unreleased] must not have a date"
                )
        else:
            if section.date is None:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: [{section.version}] needs a YYYY-MM-DD date"
                )
            try:
                _dt.date.fromisoformat(section.date)
            except ValueError as exc:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: [{section.version}] has invalid date "
                    f"{section.date!r}; use YYYY-MM-DD"
                ) from exc

            if not section.blocks:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: [{section.version}] has no change categories"
                )

        zh_blocks = [block for block in section.blocks if block.language == "zh"]
        en_blocks = [block for block in section.blocks if block.language == "en"]
        if section.blocks:
            if not zh_blocks or not en_blocks:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: [{section.version}] must list "
                    "Chinese categories first and English categories below"
                )
            if [ZH_TO_EN[block.name] for block in zh_blocks] != [
                block.name for block in en_blocks
            ]:
                raise ChangelogError(
                    f"{path}:{section.heading_line}: English categories in "
                    f"[{section.version}] must mirror the Chinese categories in the same order"
                )

        if section.version != "Unreleased" and section.version not in links:
            raise ChangelogError(
                f"{path}: missing link definition for [{section.version}]"
            )

    released = [section for section in sections if section.version != "Unreleased"]
    keys = [(version_key(section.version), section.version) for section in released]
    for (previous_key, previous_version), (current_key, current_version) in zip(
        keys, keys[1:]
    ):
        if previous_key == current_key:
            raise ChangelogError(
                f"{path}: versions [{previous_version}] and [{current_version}] "
                "compare equal; use distinct versions"
            )
        if previous_key < current_key:
            raise ChangelogError(
                f"{path}: versions must be newest first; [{previous_version}] "
                f"comes before newer [{current_version}]"
            )

    return Changelog(path=path, versions=sections, links=links)


def resolve_marketing_version(root: Path, override: str | None) -> str:
    if override:
        return override.strip()

    project = root / "Sileo.xcodeproj" / "project.pbxproj"
    if not project.is_file():
        raise ChangelogError(f"{project} does not exist; pass --version for a standalone check")
    try:
        text = project.read_text(encoding="utf-8")
    except OSError as exc:
        raise ChangelogError(f"cannot read {project}: {exc}") from exc

    versions = {
        match.group(1).strip().strip('"')
        for match in MARKETING_VERSION_RE.finditer(text)
    }

    # The project has several targets (upstream app, daemon, wrapper, demo,
    # tests) with their own MARKETING_VERSION values. The released package is
    # the RootHide fork's Sileo app target, identified by SILEO_ROOTHIDE_LINK
    # and Sileo/Info.plist.
    app_versions: set[str] = set()
    for chunk in text.split("isa = XCBuildConfiguration;")[1:]:
        if "SILEO_ROOTHIDE_LINK" not in chunk:
            continue
        info_plist = re.search(r'INFOPLIST_FILE = "?([^";\n]+)"?;', chunk)
        if info_plist is None or not info_plist.group(1).strip().endswith("/Sileo/Info.plist"):
            continue
        app_versions.update(
            match.group(1).strip().strip('"')
            for match in MARKETING_VERSION_RE.finditer(chunk)
        )
    if app_versions:
        versions = app_versions

    if not versions:
        raise ChangelogError(f"{project} has no MARKETING_VERSION")
    if len(versions) > 1:
        raise ChangelogError(
            f"{project} has multiple MARKETING_VERSION values: {', '.join(sorted(versions))}"
        )
    return versions.pop()


def render_notes(section: VersionSection) -> str:
    body = list(section.body)
    first_en = next(
        (block for block in section.blocks if block.language == "en"), None
    )

    if first_en is None:
        lines = body
    else:
        index = first_en.heading_line - section.heading_line - 1
        zh_lines = body[:index]
        en_lines = body[index:]
        while zh_lines and not zh_lines[-1].strip():
            zh_lines.pop()
        while en_lines and not en_lines[0].strip():
            en_lines.pop(0)
        if any(line.strip() for line in zh_lines) and any(
            line.strip() for line in en_lines
        ):
            lines = zh_lines + ["", "---", ""] + en_lines
        else:
            lines = zh_lines + en_lines

    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    return "\n".join(lines)


def render_github_body(section: VersionSection) -> str:
    version = section.version
    notes = render_notes(section)
    template = f"""
适用于 iOS 15 及以上。请按设备的越狱环境选择一个安装包。

| 越狱环境 | 安装包后缀 | 验证状态 |
| --- | --- | --- |
| 传统 rootful | `rootful_arm.deb` | 待填写 |
| 标准 rootless | `rootless_arm64.deb` | 待填写 |
| RootHide | `roothide_arm64e.deb` | 待填写 |

**SHA-256**

```text
<SHA-256>  Sileo_{version}_rootful_arm.deb
<SHA-256>  Sileo_{version}_rootless_arm64.deb
<SHA-256>  Sileo_{version}_roothide_arm64e.deb
```
"""
    return f"{notes}\n{template}" if notes else template.lstrip("\n")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Validate CHANGELOG.md and extract per-version release notes."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Repository root (default: the parent of this script's directory).",
    )
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument(
        "--check",
        action="store_true",
        help="Verify the current MARKETING_VERSION has a valid changelog section.",
    )
    action.add_argument(
        "--notes",
        metavar="VERSION",
        help="Print the changelog body for one version.",
    )
    parser.add_argument(
        "--version",
        help="Override MARKETING_VERSION for --check; useful for standalone tests.",
    )
    parser.add_argument(
        "--github",
        action="store_true",
        help="With --notes, append the GitHub Release environment table and SHA placeholders.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    if args.github and not args.notes:
        print("error: --github requires --notes VERSION", file=sys.stderr)
        return 2

    root = args.root.resolve()
    path = root / "CHANGELOG.md"

    try:
        changelog = parse_changelog(path)

        if args.check:
            version = resolve_marketing_version(root, args.version)
            if changelog.by_version(version) is None:
                raise ChangelogError(
                    f"{path}: no section for MARKETING_VERSION {version}; add:\n"
                    f"## [{version}] - YYYY-MM-DD"
                )
            return 0

        section = changelog.by_version(args.notes)
        if section is None:
            available = ", ".join(item.version for item in changelog.versions)
            raise ChangelogError(
                f"{path}: no section for version {args.notes}; available: {available}"
            )
        print(render_github_body(section) if args.github else render_notes(section))
        return 0
    except ChangelogError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
