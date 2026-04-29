# Secret-Manager *structure* only. Values are populated out-of-band:
#
#   aws secretsmanager put-secret-value \
#     --secret-id messaging/<env>/guardian \
#     --secret-string '{"key":"<128-hex>"}'
#
# Recovery window is 7 days for every secret — accidental destroys are
# undoable for a week.

resource "aws_secretsmanager_secret" "rds" {
  name                    = "${var.name_prefix}/rds"
  description             = "RDS Postgres master password (key=password)"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "guardian" {
  name                    = "${var.name_prefix}/guardian"
  description             = "Guardian JWT signing key (key=key); rotate quarterly."
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "twilio" {
  name                    = "${var.name_prefix}/twilio"
  description             = "Twilio SMS credentials (keys: account_sid, auth_token, from_number)"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "livekit" {
  name                    = "${var.name_prefix}/livekit"
  description             = "LiveKit API key + secret (keys: api_key, api_secret)"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "apns" {
  name                    = "${var.name_prefix}/apns"
  description             = "APNs HTTP/2 ES256 .p8 + key id + team id"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "fcm" {
  name                    = "${var.name_prefix}/fcm"
  description             = "Firebase service-account JSON for FCM v1 API"
  recovery_window_in_days = 7
}
