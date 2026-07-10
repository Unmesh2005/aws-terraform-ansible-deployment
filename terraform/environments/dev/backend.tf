# =============================================================================
# DEV ENVIRONMENT — Remote State Backend
# =============================================================================
# INTERVIEW POINT: This configures Terraform to store its state in S3 instead
# of locally. The DynamoDB table provides state locking — if two people run
# 'terraform apply' simultaneously, only one will proceed. The other will
# wait until the lock is released.
#
# NOTE: Update the bucket and dynamodb_table values after running the bootstrap.
# =============================================================================

terraform {
  backend "s3" {
    bucket         = "terraform-ansible-infra-tfstate-05dfdf72"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "terraform-ansible-infra-tfstate-locks"      # From bootstrap output
    encrypt        = true
  }
}
