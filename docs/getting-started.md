# Getting started with Sequoia-Server

## Prerequisites
Docker usable without sudo, and Sequoia-HAL at `../Sequoia-HAL`. A PostgreSQL database and the settings in `.env.example` to run.

## Build
```bash
make setup
make build
```

## Run
```bash
make -C docker run
```

See the problems below before using the Compose files or helper scripts.

## Test
```bash
make test
```

## Troubleshooting
- `docker/docker-compose.yml` and `docker-compose.dev.yml` are not valid YAML, and `scripts/run_dev.sh`, `scripts/generate_protos.sh`, `docker/setup.sh`, `docker/build.sh` and `docker/check-prereqs.sh` fail a shell syntax check. Line breaks appear to be damaged.
- `make deploy-*`, `run-*`, `format` and `cppcheck` point at Sequoia-Client paths, not the server.
