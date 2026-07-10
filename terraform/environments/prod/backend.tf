# =============================================================================
# PROD ENVIRONMENT — Remote State Backend
# =============================================================================

terraform {
  backend "s3" {
    bucket         = "terraform-ansible-infra-tfstate-05dfdf72"
    key            = "prod/terraform.tfstate"                     # Different key from dev!
    region         = "us-east-1"
    dynamodb_table = "terraform-ansible-infra-tfstate-locks"
    encrypt        = true
  }
}
