terraform {
  backend "s3" {
    key          = "banco/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}
