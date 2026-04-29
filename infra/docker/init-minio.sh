#!/bin/sh
# One-shot init: create dev buckets in MinIO and make `avatars-dev` publicly readable.
set -eu

ENDPOINT="${MINIO_ENDPOINT:-http://minio:9000}"
USER="${MINIO_ROOT_USER:-minioadmin}"
PASS="${MINIO_ROOT_PASSWORD:-minioadmin}"

echo "[init-minio] waiting for MinIO at $ENDPOINT ..."
until mc alias set local "$ENDPOINT" "$USER" "$PASS" >/dev/null 2>&1; do
  sleep 1
done

for bucket in media-dev backups-dev avatars-dev; do
  if mc ls "local/$bucket" >/dev/null 2>&1; then
    echo "[init-minio] bucket exists: $bucket"
  else
    mc mb "local/$bucket"
    echo "[init-minio] created bucket: $bucket"
  fi
done

echo "[init-minio] making avatars-dev publicly readable"
mc anonymous set download local/avatars-dev

echo "[init-minio] done"
