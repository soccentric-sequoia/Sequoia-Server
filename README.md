# Sequoia-Server

## Overview
Sequoia-Server is the C++ backend of the Sequoia test suite: a gRPC server for device clients and a Drogon REST API, storing data in PostgreSQL. It is built in Docker for x86_64 Linux.

## How it fits
![How Sequoia-Server fits in](docs/diagrams/system.drawio.svg)

Sequoia-Client streams results to it over gRPC, and Sequoia-Dashboard uses its REST API. It generates code from the protos in Sequoia-HAL.

## Getting started
See [Getting started](docs/getting-started.md).
Background and earlier notes: [overview](docs/overview.md).

## License

Dual licensed: AGPL-3.0-only (see [LICENSE](LICENSE)), or a production license for closed-source products (contact info@soccentric.com). Third-party code keeps its own license.
