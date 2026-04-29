#!/usr/bin/env bash
# Monthly restore drill — pulls the latest backup, decrypts, restores into
# a *transient* RDS instance, runs row-count + spot-check queries, then
# tears the instance down.
#
# Required env (same as backup-db.sh, plus):
#   STAGING_VPC_SECURITY_GROUP_ID
#   STAGING_DB_SUBNET_GROUP

set -euo pipefail

: "${BACKUP_BUCKET:?missing}"
: "${GPG_RECIPIENT:?missing}"
: "${PGUSER:?missing}"

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
restore_id="restore-drill-${stamp}"
restore_pass="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)"

echo "[drill] picking latest backup"
latest_key=$(aws s3api list-objects-v2 \
    --bucket "$BACKUP_BUCKET" \
    --prefix postgres/ \
    --query 'reverse(sort_by(Contents, &LastModified))[0].Key' \
    --output text)

echo "[drill] downloading ${latest_key}"
aws s3 cp "s3://${BACKUP_BUCKET}/${latest_key}" /tmp/backup.dump.gpg

echo "[drill] decrypting"
gpg --batch --yes --decrypt --output /tmp/backup.dump /tmp/backup.dump.gpg

echo "[drill] creating transient RDS instance"
aws rds create-db-instance \
    --db-instance-identifier "$restore_id" \
    --db-instance-class db.t4g.small \
    --engine postgres \
    --engine-version 16.3 \
    --allocated-storage 20 \
    --master-username "$PGUSER" \
    --master-user-password "$restore_pass" \
    --vpc-security-group-ids "$STAGING_VPC_SECURITY_GROUP_ID" \
    --db-subnet-group-name "$STAGING_DB_SUBNET_GROUP" \
    --publicly-accessible false \
    --no-multi-az \
    --backup-retention-period 0

echo "[drill] waiting for instance to become available (~5 min)"
aws rds wait db-instance-available --db-instance-identifier "$restore_id"

endpoint=$(aws rds describe-db-instances \
    --db-instance-identifier "$restore_id" \
    --query 'DBInstances[0].Endpoint.Address' \
    --output text)

echo "[drill] restoring"
PGPASSWORD="$restore_pass" pg_restore \
    --host="$endpoint" --username="$PGUSER" \
    --dbname=postgres --create --no-owner --no-acl \
    --jobs=4 \
    /tmp/backup.dump

echo "[drill] sanity checks"
PGPASSWORD="$restore_pass" psql --host="$endpoint" --username="$PGUSER" \
    --dbname="$PGDATABASE" \
    --command 'SELECT count(*) AS users FROM users;
               SELECT count(*) AS conversations FROM conversations;
               SELECT count(*) AS messages FROM messages;'

echo "[drill] tearing down"
aws rds delete-db-instance \
    --db-instance-identifier "$restore_id" \
    --skip-final-snapshot \
    --delete-automated-backups

rm -f /tmp/backup.dump /tmp/backup.dump.gpg
echo "[drill] OK"
