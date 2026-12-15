data "aws_ssm_parameter" "vpc" {
  name = "/oficina/rede/vpc-id"
}

data "aws_ssm_parameter" "sub_redes_privadas" {
  name = "/oficina/rede/sub-redes-privadas"
}

data "aws_ssm_parameter" "sg_dos_nos" {
  name = "/oficina/rede/sg-dos-nos"
}
