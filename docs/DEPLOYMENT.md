# Deployment Guide

Arisoo supports three deployment runtimes via `arisoo deploy status` and `arisoo deploy generate --runtime <runtime> --out <dir>`.

| Runtime | Best For | Memory Model | Autostart | External APFS PGDATA |
| --- | --- | --- | --- | --- |
| **`native`** *(recommended primary)* | On-premise Mac Studio / Mac mini | ~15–30 MiB RSS, direct unified RAM | `launchd` (`KeepAlive`) | Direct host POSIX + Keychain |
| **`apple-container`** | Stateless / isolated OCI jobs on Apple Silicon | Fixed VM sizing (no `VZMemoryBalloonDevice` in `1.8.0` / `containerization 0.61.0`) | Manual / wrapper (`#286`, `#2142` open) | Known `chown`/virtiofs limits (`#1830` open) |
| **`docker` / `orbstack`** | Companion Postgres, Metabase, Linux hosts, CI | Shared VM with dynamic memory reclaim (OrbStack) | `restart: unless-stopped` | Verified bind mounts |

## Recommended Production Topology on macOS

1. Run **Arisoo** natively (`--runtime native`) under `launchd` so DuckDB 2.0, DuckLake 1.1, collectors, Web UI, and stdio/HTTP MCP talk directly to local Parquet storage and macOS Keychain with zero VM overhead.
2. Run companion stateful Linux services (PostgreSQL catalog, Metabase JVM) on **Docker / OrbStack** until upstream `apple/container` lands `VZMemoryBalloonDevice` reclamation (`#1698`, `#1867`), `--restart` autostart (`#286`, `#2142`), and external APFS `chown` fixes (`#1830`).

> Research note: experimental virtio/physical-backing reclamation in `principalwater/SwiftOSPrimitives` and `principalwater/ContainerWorkspace` (`CHECKPOINT-2026-10-18.md`) has verified lab reclamation (`1304/1340 MiB` retired in `1.08–1.18 s`), with all five production gates still open. Once those gates close or upstream Apple Containerization ships native ballooning, `apple-container` can graduate to the single default container runtime without changing Arisoo's configuration or SQL models.

## Commands

```bash
arisoo deploy status
arisoo deploy generate --runtime native --config arisoo.toml --out ./deploy/native
arisoo deploy generate --runtime apple-container --config arisoo.toml --out ./deploy/apple
arisoo deploy generate --runtime orbstack --config arisoo.toml --out ./deploy/orbstack
```
