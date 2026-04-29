# LiveKit SFU on Fargate.
#
# - Signaling (WebSocket) goes through an ALB on 443.
# - Media (UDP/RTP) needs a Network Load Balancer with UDP listeners,
#   or — more commonly in production — a coturn farm in front of LiveKit.
#   For a starter setup, we expose UDP 7882 directly via NLB.
# - For real WAN deployments, run coturn on EC2 ASG (UDP 3478) and
#   configure LiveKit's `rtc.turn_servers`. See `turn.tf` for the
#   *commented* skeleton.

resource "aws_cloudwatch_log_group" "livekit" {
  name              = "/ecs/${var.name_prefix}-livekit"
  retention_in_days = 30
}

resource "aws_security_group" "alb" {
  name   = "${var.name_prefix}-livekit-alb"
  vpc_id = var.vpc_id

  ingress { from_port = 443  to_port = 443  protocol = "tcp" cidr_blocks = ["0.0.0.0/0"] }
  egress  { from_port = 0    to_port = 0    protocol = "-1"  cidr_blocks = ["0.0.0.0/0"] }
}

resource "aws_security_group" "livekit" {
  name   = "${var.name_prefix}-livekit"
  vpc_id = var.vpc_id

  # Signaling from ALB
  ingress {
    from_port       = 7880
    to_port         = 7880
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }
  # WebRTC TCP fallback from anywhere
  ingress { from_port = 7881 to_port = 7881 protocol = "tcp" cidr_blocks = ["0.0.0.0/0"] }
  # WebRTC UDP from anywhere
  ingress { from_port = 7882 to_port = 7882 protocol = "udp" cidr_blocks = ["0.0.0.0/0"] }
  egress  { from_port = 0    to_port = 0    protocol = "-1"  cidr_blocks = ["0.0.0.0/0"] }
}

resource "aws_lb" "signaling" {
  name               = "${var.name_prefix}-livekit-alb"
  load_balancer_type = "application"
  subnets            = var.public_subnet_ids
  security_groups    = [aws_security_group.alb.id]
  idle_timeout       = 600
}

resource "aws_lb_target_group" "signaling" {
  name        = "${var.name_prefix}-livekit"
  port        = 7880
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path    = "/"
    matcher = "200"
  }
}

resource "aws_lb_listener" "signaling" {
  load_balancer_arn = aws_lb.signaling.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.signaling.arn
  }
}

# IAM
data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "execution" {
  name               = "${var.name_prefix}-livekit-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "execution_secrets" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.livekit_secret_arn]
  }
}

resource "aws_iam_role_policy" "execution_secrets" {
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secrets.json
}

# Cluster + task ---------------------------------------------------------------

resource "aws_ecs_cluster" "this" {
  name = "${var.name_prefix}-livekit"
}

data "aws_region" "current" {}

resource "aws_ecs_task_definition" "livekit" {
  family                   = "${var.name_prefix}-livekit"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "1024"
  memory                   = "2048"
  execution_role_arn       = aws_iam_role.execution.arn

  container_definitions = jsonencode([
    {
      name      = "livekit"
      image     = var.image
      essential = true
      portMappings = [
        { containerPort = 7880, protocol = "tcp" },
        { containerPort = 7881, protocol = "tcp" },
        { containerPort = 7882, protocol = "udp" },
      ]
      command = ["--bind", "0.0.0.0"]
      secrets = [
        { name = "LIVEKIT_KEYS_PAIR", valueFrom = var.livekit_secret_arn }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.livekit.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = "livekit"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "livekit" {
  name            = "${var.name_prefix}-livekit"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.livekit.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.livekit.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.signaling.arn
    container_name   = "livekit"
    container_port   = 7880
  }
}
