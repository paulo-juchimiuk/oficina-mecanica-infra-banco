locals {
  contrato = {
    "/oficina/banco/endereco"                 = aws_db_instance.oficina.address
    "/oficina/banco/porta"                    = tostring(aws_db_instance.oficina.port)
    "/oficina/banco/nome"                     = aws_db_instance.oficina.db_name
    "/oficina/banco/sg"                       = aws_security_group.banco.id
    "/oficina/banco/segredo-mestre-arn"       = aws_db_instance.oficina.master_user_secret[0].secret_arn
    "/oficina/banco/segredo-autenticacao-arn" = aws_secretsmanager_secret.autenticacao.arn
  }
}

resource "aws_ssm_parameter" "contrato" {
  for_each = local.contrato

  name  = each.key
  type  = "String"
  value = each.value
}
