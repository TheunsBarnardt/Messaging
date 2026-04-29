#!/usr/bin/env bash
# Out-of-band logical backup: pg_dump → S3, gpg-encrypted.
#
# Run from a small EC2 instance (or CodeBuild job) inside the VPC so it
# can reach RDS. Keeps 30 days; lifecycle on the bucket handles aging.
#
# Required env:
#   PGHOST, PGUSER, PGDATABASE, PGPASSWORD
#   BACKUP_BUCKET                (e.g. messaging-prod-backups)
#   GPG_RECIPIENT                (key id, must be imported)
#   AWS_REGION

set -euo pipefail

: "${PGHOST:?missing}"
: "${PGUSER:?missing}"
: "${PGDATABASE:?missing}"
: "${BACKUP_BUCKET:?missing}"
: "${GPG_RECIPIENT:?missing}"

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
filename="${PGDATABASE}-${stamp}.dump.gpg"
local_path="/tmp/${filename}"

echo "[backup] dumping ${PGDATABASE} from ${PGHOST}"
pg_dump --format=custom --compress=9 \
        --no-owner --no-acl \
        --jobs=4 \
        --file=- "$PGDATABASE" \
| gpg --batch --yes --trust-model=always \
      --recipient "$GPG_RECIPIENT" \
      --encrypt --output "$local_path"

bytes=$(stat -c%s "$local_path")
echo "[backup] dump size: $((bytes / 1024 / 1024)) MB"

aws s3 cp "$local_path" "s3://${BACKUP_BUCKET}/postgres/${filename}" \
    --storage-class STANDARD_IA

# Sanity: read it back and confirm size matches.
remote_bytes=$(aws s3api head-object \
    --bucket "$BACKUP_BUCKET" \
    --key "postgres/${filename}" \
    --query 'ContentLength' --output text)

if [ "$bytes" != "$remote_bytes" ]; then
    echo "[backup] FAIL: local=$bytes remote=$remote_bytes" >&2
    exit 1
fi

rm -f "$local_path"
echo "[backup] OK ${filename}"
