resource "aws_instance" "k3s" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.k3s_instance_type
  subnet_id                   = aws_subnet.public[0].id
  private_ip                  = local.k3s_private_ip
  vpc_security_group_ids      = [aws_security_group.k3s.id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.k3s.name
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.k3s_root_volume_size
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/templates/k3s-user-data.sh.tftpl", {
    cluster_name = local.name
    aws_region   = var.aws_region
  })

  depends_on = [
    aws_iam_role_policy_attachment.k3s_ssm_core,
    aws_iam_role_policy_attachment.k3s_ecr_read,
    aws_iam_role_policy.k3s_runtime,
  ]

  tags = { Name = "${local.name}-k3s" }
}

resource "aws_instance" "opensearch" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.opensearch_instance_type
  subnet_id                   = aws_subnet.public[0].id
  private_ip                  = local.opensearch_private_ip
  vpc_security_group_ids      = [aws_security_group.opensearch.id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.opensearch.name
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.opensearch_root_volume_size
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/templates/opensearch-user-data.sh.tftpl", {
    cluster_name = local.name
  })

  depends_on = [
    aws_iam_role_policy_attachment.opensearch_ssm_core,
  ]

  tags = { Name = "${local.name}-opensearch" }
}
