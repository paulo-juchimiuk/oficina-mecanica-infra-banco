variable "regiao" {
  description = "Regiao da AWS onde o banco e criado"
  type        = string
  default     = "us-east-1"
}

variable "nome" {
  description = "Identificador da instancia, nome do banco e usuario mestre"
  type        = string
  default     = "oficina"
}

variable "classe_da_instancia" {
  description = "Classe da instancia do RDS"
  type        = string
  default     = "db.t4g.micro"
}

variable "versao_do_postgresql" {
  description = "Versao major do PostgreSQL"
  type        = string
  default     = "18"
}

variable "tamanho_do_disco" {
  description = "Tamanho do disco gp3, em GiB"
  type        = number
  default     = 20
}

variable "multi_az" {
  description = "Mantem uma replica de espera em outra zona, com failover automatico"
  type        = bool
  default     = false
}
