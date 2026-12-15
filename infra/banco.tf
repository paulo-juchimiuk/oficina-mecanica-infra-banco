resource "aws_db_subnet_group" "oficina" {
  name       = var.nome
  subnet_ids = split(",", data.aws_ssm_parameter.sub_redes_privadas.insecure_value)
}

resource "aws_security_group" "banco" {
  name        = "${var.nome}-banco"
  description = "Banco gerenciado da oficina"
  vpc_id      = data.aws_ssm_parameter.vpc.insecure_value

  tags = {
    Name = "${var.nome}-banco"
  }
}

resource "aws_vpc_security_group_ingress_rule" "banco_a_partir_dos_nos" {
  security_group_id            = aws_security_group.banco.id
  referenced_security_group_id = data.aws_ssm_parameter.sg_dos_nos.insecure_value
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "banco_saida" {
  security_group_id = aws_security_group.banco.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_db_instance" "oficina" {
  identifier                  = var.nome
  db_name                     = var.nome
  username                    = var.nome
  engine                      = "postgres"
  engine_version              = var.versao_do_postgresql
  instance_class              = var.classe_da_instancia
  allocated_storage           = var.tamanho_do_disco
  storage_type                = "gp3"
  multi_az                    = var.multi_az
  publicly_accessible         = false
  manage_master_user_password = true
  skip_final_snapshot         = true
  deletion_protection         = false
  apply_immediately           = true
  backup_retention_period     = 0
  db_subnet_group_name        = aws_db_subnet_group.oficina.name
  vpc_security_group_ids      = [aws_security_group.banco.id]
}
