#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ -f .env ]]; then
  set -a
  source .env
  set +a
else
  echo "No .env found — copy .env.example to .env and fill in JWT_SECRET (required) and the SMTP credentials first." >&2
fi

if [[ -z "${JWT_SECRET:-}" ]]; then
  echo "JWT_SECRET is not set. It is required (no default exists): put a securely generated value of at least 32 bytes in .env," >&2
  echo "for example the output of: openssl rand -base64 48" >&2
  exit 1
fi

./mvnw spring-boot:run
