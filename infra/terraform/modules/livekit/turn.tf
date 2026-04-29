# --- coturn (TURN servers) ---
#
# *Skeleton only.* coturn needs a public IP per node, which means an EC2
# Auto Scaling Group with `associate_public_ip_address=true` (or one EIP
# per instance) — Fargate doesn't fit, since tasks share an ALB/NLB IP.
#
# Real production looks like:
#
#   - 2-3 c7gn.large instances across AZs
#   - Each runs `coturn` with `static-auth-secret` shared with LiveKit
#   - LiveKit's runtime config lists them as `rtc.turn_servers`
#   - Health-checked via TCP/3478 (or UDP, more involved)
#   - Scale: ~1 Mbps per concurrent video participant, so a c7gn.large
#     handles 200-300 participants comfortably
#
# Below is a one-instance starter — uncomment and adapt when ready.
#
# data "aws_ami" "ubuntu" {
#   most_recent = true
#   filter {
#     name   = "name"
#     values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
#   }
#   owners = ["099720109477"]
# }
#
# resource "aws_security_group" "coturn" {
#   name   = "${var.name_prefix}-coturn"
#   vpc_id = var.vpc_id
#   ingress {
#     from_port = 3478 to_port = 3478 protocol = "udp" cidr_blocks = ["0.0.0.0/0"]
#   }
#   ingress {
#     from_port = 3478 to_port = 3478 protocol = "tcp" cidr_blocks = ["0.0.0.0/0"]
#   }
#   ingress {
#     from_port = 49152 to_port = 65535 protocol = "udp" cidr_blocks = ["0.0.0.0/0"]
#   }
#   egress { from_port = 0 to_port = 0 protocol = "-1" cidr_blocks = ["0.0.0.0/0"] }
# }
#
# resource "aws_launch_template" "coturn" {
#   name_prefix   = "${var.name_prefix}-coturn-"
#   image_id      = data.aws_ami.ubuntu.id
#   instance_type = "c7gn.large"
#   user_data = base64encode(templatefile("${path.module}/coturn-userdata.sh", {
#     turn_secret = "<from-secrets-manager>"
#     realm       = "media.${var.domain}"
#   }))
#   network_interfaces {
#     associate_public_ip_address = true
#     security_groups             = [aws_security_group.coturn.id]
#   }
# }
