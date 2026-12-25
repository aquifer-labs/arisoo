# Third-Party Notices

Arisoo builds on and draws architectural inspiration from the following open-source projects, all distributed under the MIT License:

- **DuckDB** (`https://github.com/duckdb/duckdb`) — MIT License. Linked dynamically at runtime via the DuckDB C API (`libduckdb.dylib` / `duckdb.h`).
- **DuckLake** (`https://github.com/duckdb/ducklake`) — MIT License. Used as the open lakehouse table and catalog format via DuckDB's `ducklake` extension.
- **DuckDB Dux** (`https://github.com/duckdb/dux`) — MIT License. Inspiration for native macOS/Swift ergonomics and unified multi-database SQL federation.

## Apache Ossie Semantic Layer Specification

Arisoo bundles a pinned copy of the **Apache Ossie** Core Metadata JSON Schema for native semantic model validation and interoperability (`docs/specs/ossie-schema.json`), licensed under the Apache License, Version 2.0:

- **Apache Ossie** (`https://github.com/apache/ossie`) — Apache License 2.0, Copyright The Apache Software Foundation.
- Pinned commit: `8a02c2f55785e204309b5c4d78cd94c05646b83f` (`2026-12-25T09:40:51Z`)
- Source file: `core-spec/ossie-schema.json` (version `0.3.0.dev0`)
- SHA-256: `b19c09a4f917130f0027e904497cf72fd643e6c88d4d7631c7f36f0862e244`
- License text: `https://www.apache.org/licenses/LICENSE-2.0`

## Clean-Room Design Lineage (macOS Native & MCP Patterns)

Arisoo's `ArisooApple` module (read-only Bear/Notes SQLite snapshots, bounded protobuf decoding, owner-only Unix socket Capability Host IPC, code-signature checks, helper tethering) and dual-era MCP `2026-07-28` routing in `ArisooMCP` are independent clean-room Swift implementations. They reference protocol and architecture concepts from the following MIT-licensed projects without copying source code or implying endorsement:

- **remctl** (`https://github.com/viticci/remctl`) — `Copyright (c) 2026 RemCTL contributors`
- **mailctl** (`https://github.com/viticci/mailctl`) — `Copyright (c) 2026 Federico Viticci`
- **notesctl** (`https://github.com/viticci/notesctl`) — `Copyright (c) 2026 Federico Viticci`
- **MacRemote** (`https://github.com/viticci/MacRemote`) — `Copyright (c) 2026 Federico Viticci`
- **frames-cli** (`https://github.com/viticci/frames-cli`) — `Copyright (c) 2026 Federico Viticci`
- **shortcuts-playground-plugin** (`https://github.com/viticci/shortcuts-playground-plugin`) — `Copyright (c) 2026 Federico Viticci / MacStories`

### Explicit Asset Exclusions

The following assets are **excluded** from Arisoo and are not covered by or redistributed under Arisoo's license:

- `MacRemote/Resources/ConnectedAppIcons` (including `MANIFEST.json`, `t3code.png`, `grok-light.png`, `grok-dark.png`, `raycast-light.png`, `raycast-dark.png`, and any other third-party vendor logos or brand artwork). Arisoo uses Apple SF Symbols exclusively.
- `frames-cli` external Apple Frames product bezel asset packs (unofficial product imagery downloaded separately outside the MIT repository).
- Private Apple frameworks (`ReminderKit`, `NotesShared`, `PaperKit`, or anything under `/System/Library/PrivateFrameworks/`) are strictly excluded from Arisoo.

### MIT License Text (Applies to the Listed Open-Source Projects)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
