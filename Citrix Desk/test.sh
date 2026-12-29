#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
swiftc Client.swift Tests/ClientTests.swift -o .build/ClientTests
timeout 30s .build/ClientTests
swiftc Client.swift Model.swift Desk.swift -o .build/CitrixDesk
