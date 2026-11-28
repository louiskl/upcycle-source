# Contributing

Please open an issue describing the problem, exact device model and reproducible
steps before adding support for another protocol. Separate a packet-parser fix
from UI changes where possible.

Explain the provenance of new protocol details, code, tables and captures. Do not
submit proprietary SDK code or copied material without compatible permission.
Preserve existing notices and document upstream references. Contributions to
this project are submitted under its GPL-3.0-only license.

For code changes, run the app test target as documented in docs/BUILDING.md.
Parser changes should include meaningful boundary/invalid-packet coverage.
Changes affecting a bike must distinguish simulator checks from real hardware.
New user-facing strings belong in the String Catalogs in all supported languages.

Do not commit credentials, signing material, private health data, Xcode user
state or generated build products. Use your own Apple signing configuration.
