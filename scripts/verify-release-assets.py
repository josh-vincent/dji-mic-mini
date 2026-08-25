#!/usr/bin/env python3

import argparse
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Optional

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def fail(message: str) -> None:
    raise ValueError(message)


def verify_signature(
    sign_update: Path,
    private_key: Path,
    file_path: Path,
    signature: Optional[str] = None,
) -> None:
    command = [
        str(sign_update),
        "--verify",
        "--ed-key-file",
        str(private_key),
        str(file_path),
    ]
    if signature is not None:
        command.append(signature)
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        detail = result.stderr.strip() or result.stdout.strip() or "signature verification failed"
        fail(f"{file_path.name}: {detail}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify exact Sparkle release assets")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", required=True)
    parser.add_argument("--appcast", required=True, type=Path)
    parser.add_argument("--dmg", required=True, type=Path)
    parser.add_argument("--release-notes", required=True, type=Path)
    parser.add_argument("--private-key-file", required=True, type=Path)
    parser.add_argument("--sign-update", required=True, type=Path)
    parser.add_argument(
        "--release-base-url",
        default="https://github.com/josh-vincent/dji-mic-mini/releases/download",
    )
    arguments = parser.parse_args()

    try:
        for path in (
            arguments.appcast,
            arguments.dmg,
            arguments.release_notes,
            arguments.private_key_file,
            arguments.sign_update,
        ):
            if not path.is_file():
                fail(f"Missing release input: {path}")

        root = ET.parse(arguments.appcast).getroot()
        items = root.findall("./channel/item")
        if len(items) != 1:
            fail(f"Expected exactly one appcast item, found {len(items)}")
        item = items[0]

        short_version = item.findtext(f"{{{SPARKLE_NS}}}shortVersionString")
        build_number = item.findtext(f"{{{SPARKLE_NS}}}version")
        if short_version != arguments.version:
            fail(f"Appcast version {short_version!r} does not match {arguments.version!r}")
        if build_number != arguments.build_number:
            fail(f"Appcast build {build_number!r} does not match {arguments.build_number!r}")

        base_url = f"{arguments.release_base_url}/v{arguments.version}"
        expected_dmg_url = f"{base_url}/MicTrigger-{arguments.version}.dmg"
        expected_notes_url = f"{base_url}/MicTrigger-{arguments.version}.md"

        enclosure = item.find("enclosure")
        if enclosure is None:
            fail("Appcast item has no enclosure")
        if enclosure.get("url") != expected_dmg_url:
            fail(f"Unexpected enclosure URL: {enclosure.get('url')}")
        if enclosure.get("length") != str(arguments.dmg.stat().st_size):
            fail("DMG length does not match appcast enclosure")
        enclosure_signature = enclosure.get(f"{{{SPARKLE_NS}}}edSignature")
        if not enclosure_signature:
            fail("DMG enclosure has no Ed25519 signature")

        notes = item.find(f"{{{SPARKLE_NS}}}releaseNotesLink")
        if notes is None or notes.text != expected_notes_url:
            fail(f"Unexpected release-notes URL: {None if notes is None else notes.text}")
        if notes.get(f"{{{SPARKLE_NS}}}length") != str(arguments.release_notes.stat().st_size):
            fail("Release-notes length does not match appcast")
        notes_signature = notes.get(f"{{{SPARKLE_NS}}}edSignature")
        if not notes_signature:
            fail("Release notes have no Ed25519 signature")

        verify_signature(
            arguments.sign_update,
            arguments.private_key_file,
            arguments.appcast,
        )
        verify_signature(
            arguments.sign_update,
            arguments.private_key_file,
            arguments.dmg,
            enclosure_signature,
        )
        verify_signature(
            arguments.sign_update,
            arguments.private_key_file,
            arguments.release_notes,
            notes_signature,
        )
    except (OSError, ET.ParseError, ValueError) as error:
        print(error, file=sys.stderr)
        return 65

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
