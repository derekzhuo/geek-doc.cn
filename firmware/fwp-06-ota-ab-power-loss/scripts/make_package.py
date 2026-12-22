#!/usr/bin/env python3
"""Create the deterministic v2 OTA package used by the power-cut scenarios."""

import argparse
import struct
import zlib

IMG_MAGIC = 0x494D4731
PKG_MAGIC = 0x4F544131
IMAGE_LEN = 256
IMAGE_HDR_LEN = 32
PKG_HDR_LEN = 32


def build_image(version: int, build: int) -> bytes:
    header = struct.pack(
        "<8I", IMG_MAGIC, version, IMAGE_LEN, build, 0, 0, 0, 0
    )
    payload = bytes(
        (i * 13 + version * 17) & 0xFF for i in range(IMAGE_HDR_LEN, IMAGE_LEN)
    )
    return header + payload


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("output")
    args = parser.parse_args()

    image = build_image(2, 202)
    image_crc = zlib.crc32(image) & 0xFFFFFFFF
    package_header = struct.pack(
        "<8I", PKG_MAGIC, 2, IMAGE_LEN, image_crc, 202, 0, 0, 0
    )
    package = package_header + image
    with open(args.output, "wb") as handle:
        handle.write(package)

    print(f"PKG_BUILD version=2 image_len={IMAGE_LEN} image_crc=0x{image_crc:08x}")
    print(f"PKG_FILE_BYTES={len(package)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
