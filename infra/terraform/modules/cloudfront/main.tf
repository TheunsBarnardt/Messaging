# Issues an ACM certificate for *.<domain> and exposes the validated ARN.
# DNS records pointing subdomains at the ALBs are created in the ECS /
# LiveKit modules to avoid a cyclic dependency.
#
# NOTE: This module is named "cloudfront" because in a typical deployment
# it would also fronting apps/web with a CloudFront distribution. The
# current Next.js web client is intended for separate hosting (Vercel /
# Amplify), so we only emit the certificate here. When you decide to
# self-host the web build, add an `aws_cloudfront_distribution` here that
# fronts an S3 static-export origin or an ECS-served Next server.

data "aws_route53_zone" "this" {
  name = var.domain
}

resource "aws_acm_certificate" "this" {
  domain_name = var.domain
  subject_alternative_names = [
    "*.${var.domain}",
  ]
  validation_method = "DNS"

  lifecycle { create_before_destroy = true }
}

resource "aws_route53_record" "validation" {
  for_each = {
    for dvo in aws_acm_certificate.this.domain_validation_options :
    dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  zone_id = data.aws_route53_zone.this.zone_id
  name    = each.value.name
  type    = each.value.type
  records = [each.value.record]
  ttl     = 60
}

resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}

# DNS records for api/livekit subdomains live at the root (main.tf) so
# this module sits upstream of ECS without a cycle.
