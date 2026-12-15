output "endereco_do_banco" {
  description = "Endereco da instancia do RDS, alcancavel apenas de dentro da VPC"
  value       = aws_db_instance.oficina.address
}

output "versao_do_banco" {
  description = "Versao do PostgreSQL em execucao"
  value       = aws_db_instance.oficina.engine_version_actual
}
