# OrangeFox Recovery for Redmi 10X 5G (atom)

Target: Redmi 10X 5G / MT6873 (atom), R11.3 core + R12 GUI.

This repository tracks the source patches, modified files, build scripts and snapshots for the OrangeFox atom recovery build.

## Layout

- `patches/`: cumulative patches for modified repos (`bootable/recovery`, `device/xiaomi/atom`, `build/make`, `build/soong`, `build/blueprint`)
- `scripts/`: local build and snapshot packaging scripts
- `files/`: full copies of patched files (kept in the local staging directory)
- `source/device/xiaomi/atom/`: device tree source snapshot (staged locally; binary assets are omitted from individual MCP file pushes)

Changes are committed here after each modification round.
