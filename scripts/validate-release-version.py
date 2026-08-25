#!/usr/bin/env python3

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
VERSION_PATTERN = re.compile(r"^(?:v)?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")


def parse_version(value: str) -> tuple[int, int, int]:
    match = VERSION_PATTERN.fullmatch(value)
    if match is None:
        raise ValueError(f"Invalid semantic version: {value}")
    return tuple(int(component) for component in match.groups())


def parse_build_number(value: str) -> int:
    if re.fullmatch(r"[1-9][0-9]*", value) is None:
        raise ValueError(f"Invalid build number: {value}")
    return int(value)


def appcast_versions(path: Path) -> list[tuple[tuple[int, int, int], int]]:
    root = ET.parse(path).getroot()
    versions: list[tuple[tuple[int, int, int], int]] = []
    for item in root.findall("./channel/item"):
        short_version = item.findtext(f"{{{SPARKLE_NS}}}shortVersionString")
        build_number = item.findtext(f"{{{SPARKLE_NS}}}version")
        if short_version is None or build_number is None:
            raise ValueError("Appcast item is missing Sparkle version metadata")
        versions.append((parse_version(short_version), parse_build_number(build_number)))
    if not versions:
        raise ValueError("Appcast contains no update items")
    return versions


def main() -> int:
    parser = argparse.ArgumentParser(description="Reject non-monotonic MicTrigger releases")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", required=True)
    parser.add_argument("--latest-tag")
    parser.add_argument("--latest-build")
    parser.add_argument("--appcast", type=Path)
    arguments = parser.parse_args()

    try:
        candidate_version = parse_version(arguments.version)
        candidate_build = parse_build_number(arguments.build_number)

        latest_version = None
        if arguments.latest_tag is not None:
            latest_version = parse_version(arguments.latest_tag)
            if candidate_version <= latest_version:
                raise ValueError(
                    f"Version {arguments.version} must be newer than {arguments.latest_tag}"
                )

        if arguments.latest_build is not None:
            latest_build = parse_build_number(arguments.latest_build)
            if candidate_build <= latest_build:
                raise ValueError(
                    f"Build {candidate_build} must be greater than latest build {latest_build}"
                )

        if arguments.appcast is not None:
            prior_versions = appcast_versions(arguments.appcast)
            if latest_version is not None:
                appcast_latest_version = max(version for version, _ in prior_versions)
                if appcast_latest_version != latest_version:
                    raise ValueError("Latest appcast version does not match latest release tag")
            for prior_version, prior_build in prior_versions:
                if candidate_version <= prior_version:
                    raise ValueError(
                        f"Version {arguments.version} must be newer than appcast version "
                        f"{'.'.join(str(component) for component in prior_version)}"
                    )
                if candidate_build <= prior_build:
                    raise ValueError(
                        f"Build {candidate_build} must be greater than appcast build {prior_build}"
                    )

        if (
            latest_version is not None
            and arguments.latest_build is None
            and arguments.appcast is None
        ):
            raise ValueError("A prior release requires an appcast or extracted build baseline")
    except (OSError, ET.ParseError, ValueError) as error:
        print(error, file=sys.stderr)
        return 65

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
