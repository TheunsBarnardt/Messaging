output "rds_master_password_arn" { value = aws_secretsmanager_secret.rds.arn }
output "guardian_secret_arn" { value = aws_secretsmanager_secret.guardian.arn }
output "twilio_secret_arn" { value = aws_secretsmanager_secret.twilio.arn }
output "livekit_secret_arn" { value = aws_secretsmanager_secret.livekit.arn }
output "apns_secret_arn" { value = aws_secretsmanager_secret.apns.arn }
output "fcm_secret_arn" { value = aws_secretsmanager_secret.fcm.arn }
