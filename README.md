# Sequoia-Server

Result collection server for the Sequoia hardware test system.

Sequoia-Server is a C++20 service for a Linux PC. It receives test results and logs from `Sequoia-Client` on a Intel x86 board over gRPC, stores them in PostgreSQL, and offers a REST API for `Sequoia-Dashboard`. It is for engineers who validate Sequoia boards.

## Features

- gRPC endpoint that receives results and logs from `Sequoia-Client` and acknowledges them
- REST API for test modules, runs, results, logs, configurations, templates, schedules and alerts
- Live run events and log tail as server-sent events (SSE)
- Run comparison, baselines, reports and export
- PostgreSQL storage with SQL migrations applied at start
- x86-64 build and tests in Docker; no board is needed

## Status

The server has a container build and unit tests, but this repository records no build or test result. It is **not ready to run as delivered**:

- **The first start on an empty database is expected to fail.** The migration runner (`src/db/MigrationRunner.cc`) skips SQL statements that follow a comment, so the first tables are not created and a later statement fails. This was found by reading the code.
- The Compose files `docker/docker-compose.yml` and `docker/docker-compose.dev.yml` are not valid YAML, and several helper scripts in `docker/` and `scripts/` have syntax errors.
- The server does not create a first user account.

These parts exist in the API but are incomplete:

- Runs created by REST or by a schedule are recorded only. They are not sent to a board.
- The gRPC `HalService` records a run without executing a test. Do not use its results as evidence.
- Update (OTA) progress is simulated, and no board is updated.
- Email notifications are written to the log, not sent.

No run against a real board is recorded in this repository.

## Quick start

You need:

- A Linux PC (x86-64) with Docker usable without `sudo`, GNU Make and Git
- Network access for the container image and the first build
- The `Sequoia-HAL` repository next to this one. `make setup` clones it if it is missing

```bash
git clone https://github.com/soccentric-sequoia/Sequoia-Server.git
cd Sequoia-Server
make setup
make build
make test
```

The server binary is `build/docker/sequoia-server`. It is built for Ubuntu 22.04, so run it inside the build container (`make docker-shell-server`). No make target starts the server, and the database problem above must be fixed first.

## Configuration

The server reads environment variables only. [.env.example](.env.example) lists them; the server does not load a `.env` file itself.

| Variable | Default | Meaning |
|---|---|---|
| `SEQUOIA_SESSION_SECRET` | none | **Required**, at least 32 characters. Use your own random value |
| `SEQUOIA_DB_HOST`, `SEQUOIA_DB_PORT` | `localhost`, `5432` | PostgreSQL address |
| `SEQUOIA_DB_NAME`, `SEQUOIA_DB_USER` | `sequoia`, `sequoia` | Database and user |
| `SEQUOIA_DB_PASSWORD` | none | Database password. Set your own |
| `SEQUOIA_GRPC_LISTEN` | `0.0.0.0:50051` | gRPC address |
| `SEQUOIA_HTTP_LISTEN` | `0.0.0.0:8080` | REST address |
| `SEQUOIA_REGISTRY_PATH` | `../protos/registry/modules.yaml` | List of test modules. Set it to `../Sequoia-HAL/protos/registry/modules.yaml` |
| `SEQUOIA_OTA_STORAGE_PATH` | `/var/lib/sequoia/ota` | Folder for update files; must be writable |
| `SEQUOIA_LOG_LEVEL` | `info` | Log detail |

`SEQUOIA_METRICS_LISTEN` and `SEQUOIA_CORS_ORIGINS` are read but have no effect. `etc/sequoia/server.toml` is not used by this server.

**Network:** REST uses plain HTTP and gRPC is not encrypted. Keep both ports and the database on a trusted, isolated network.

## Interfaces

| Port | Protocol | Used by |
|---|---|---|
| 50051 | gRPC | `Sequoia-Client` |
| 8080 | HTTP (REST and SSE) | `Sequoia-Dashboard`, scripts |

REST paths start with `/api/v1`:

| Area | Paths |
|---|---|
| Health, API description | `/health`, `/openapi.json` |
| Sign-in and tokens | `/auth/...` |
| Target and test modules | `/target`, `/modules` |
| Runs, results, reports | `/runs` |
| Logs, bookmarks, saved views | `/logs` |
| Configurations and templates | `/configs`, `/templates` |
| Schedules, alerts, notifications | `/schedules`, `/alerts`, `/notifications` |
| Retention, updates, backup | `/settings/retention`, `/ota`, `/backup` |

gRPC offers `ClientService.Connect`, a two-way stream for results, logs and acknowledgements, and `HalService`. The messages are defined in `Sequoia-HAL/protos`.

### Database

The schema is in `migrations/`, 10 SQL files applied in name order. Applied files are recorded in the table `schema_migrations`. Add a new numbered file for a schema change; do not edit an applied one.

## Commands

| Command | What it does |
|---|---|
| `make setup` | Check Docker, add missing plugins, clone `Sequoia-HAL` if it is absent |
| `make build` | Build the server and its tests (same as `make`) |
| `make test` | Build, then run the tests with CTest |
| `make docker-image-server` | Build the container image only |
| `make docker-shell-server` | Open a shell in the build container |
| `make docker-clean-server` | Remove the server build from inside the container |
| `make clean` | Remove `build/` |
| `make help` | List all targets |

The Makefile also holds targets that work on the sibling `../Sequoia-Client` checkout, not on this repository: `docker-build`, `docker-test`, `docker-configure`, `docker-clean`, `docker-shell`, `format`, `cppcheck`, `lint`, `doc`, `list`, `deploy*` and `run-*`. `make ci` runs the setup, `docker-build`, `docker-test` and `lint` stages, so it does not build or test the server. Use `make build` and `make test` for that.

## Testing

`make test` builds and runs the GoogleTest suites (71 test cases in the source). The migration test is skipped unless `SEQUOIA_TEST_DSN` names a PostgreSQL database, and the make target does not set it.

## Repository layout

| Path | Contents |
|---|---|
| `src/` | Server: gRPC, REST, repositories, database, orchestration |
| `migrations/` | PostgreSQL schema |
| `tests/`, `test/` | Unit and integration tests, configuration test |
| `docker/` | Container files; `Dockerfile.server` is the one used by `make build` |
| `cmake/` | Toolchain and build helpers |
| `scripts/` | Development helpers (see Status) |
| `etc/`, `cmd/`, `internal/` | Older code and configuration, not part of the server binary |
| `docs/` | Overview and diagram |

## How it fits

![How Sequoia-Server fits in](docs/diagrams/system.drawio.svg)

Sequoia-Client streams results to it over gRPC, and Sequoia-Dashboard uses its REST API. It generates code from the protos in Sequoia-HAL.

## Documentation

- [Overview](docs/overview.md) (parts are out of date; this README is checked against the code)
- [Getting started](docs/getting-started.md)
- [Changelog](CHANGELOG.md)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

Dual licensed: AGPL-3.0-only ([LICENSE](LICENSE)) or a [proprietary license](LICENSE-PROPRIETARY.md). Third-party code keeps its own license.
