resource "random_password" "autenticacao" {
  length  = 40
  special = false
}

resource "aws_secretsmanager_secret" "autenticacao" {
  name                    = "oficina/banco/autenticacao"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "autenticacao" {
  secret_id     = aws_secretsmanager_secret.autenticacao.id
  secret_string = random_password.autenticacao.result
}
