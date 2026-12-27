#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")"

if command -v scala-cli >/dev/null 2>&1; then
  SCALA_CMD=scala-cli
elif command -v scala >/dev/null 2>&1; then
  SCALA_CMD=scala
else
  echo "Neither scala-cli nor scala found on PATH" >&2
  exit 1
fi

if [[ -z "${CONTAINER_RUNTIME:-}" ]]; then
  if docker info >/dev/null 2>&1; then
    CONTAINER_RUNTIME=docker
  elif podman info >/dev/null 2>&1; then
    CONTAINER_RUNTIME=podman
  else
    echo "No usable Docker or Podman runtime found" >&2
    exit 1
  fi
fi
export CONTAINER_RUNTIME

mkdir -p out
CODEGEN_BIN="out/skunk-codegen-$(uname -m)-$(uname | tr '[:upper:]' '[:lower:]')"
blood build -o "$CODEGEN_BIN"

codegen() {
  "$CODEGEN_BIN" \
    -use-docker-image=postgres:17-alpine \
    -output-dir=test-generated \
    -pkg-name=generated \
    -exclude-tables=unsupported_yet \
    "$@"
}

echo "Testing generated Scala with $CONTAINER_RUNTIME"
codegen -source-dir=test/migrations -force=true
"$SCALA_CMD" run PgCodeGenTest.scala -source:future -Werror

# A file inside the cache directory is removed by regeneration and retained by a cache hit.
generated_row=$(find test-generated/generated -name TestRow.scala -print -quit)
cache_marker="$(dirname "$generated_row")/.test-cache-marker"
connection_container=""
cleanup() {
  rm -f -- "$cache_marker"
  if [[ -n "$connection_container" ]]; then
    "$CONTAINER_RUNTIME" rm -f "$connection_container" >/dev/null
  fi
}
trap cleanup EXIT

touch "$cache_marker"
codegen -source-dir=test/migrations -force=true
if [[ -e "$cache_marker" ]]; then
  echo "-force=true did not regenerate the cached files" >&2
  exit 1
fi

touch "$cache_marker"
codegen -source-dir=test/migrations -force=false
codegen -source-dir=test/migrations_copy -force=false
if [[ ! -f "$cache_marker" ]]; then
  echo "Expected a cache hit for unchanged migrations, including with a non-SQL file added" >&2
  exit 1
fi

echo "Testing code generation with a connection URL"
name="skunk-codegen-uri-test-$$-$RANDOM"
"$CONTAINER_RUNTIME" run --rm --detach --name "$name" \
  --publish 127.0.0.1::5432 --env POSTGRES_PASSWORD=postgres postgres:17-alpine
connection_container="$name"
address=$("$CONTAINER_RUNTIME" port "$connection_container" 5432/tcp)
codegen -source-dir=test/migrations -force=true \
  "-use-connection=postgresql://postgres:postgres@$address/postgres"
"$CONTAINER_RUNTIME" rm -f "$connection_container"
connection_container=""

echo "Testing failure on invalid SQL"
if codegen -source-dir=test/migrations_invalid -force=true; then
  echo "Invalid SQL did not fail code generation" >&2
  exit 1
fi
