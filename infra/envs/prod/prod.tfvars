###############################################################################
# prod.tfvars - operator-visible knobs only.
# Replace alarm_email with a real address to get alarm notifications.
###############################################################################

region      = "us-east-1"
dr_region   = "us-west-2"
environment = "prod"
name_prefix = "fraudlens-prod"

# Networking
vpc_cidr                  = "10.40.0.0/16"
azs                       = ["us-east-1a", "us-east-1b", "us-east-1c"]
public_subnet_cidrs       = ["10.40.1.0/24", "10.40.2.0/24", "10.40.3.0/24"]
private_app_subnet_cidrs  = ["10.40.11.0/24", "10.40.12.0/24", "10.40.13.0/24"]
private_data_subnet_cidrs = ["10.40.21.0/24", "10.40.22.0/24", "10.40.23.0/24"]
create_nat_gateway        = true
enable_flow_logs          = false

# Cost / size
aurora_min_capacity                   = 0.5
aurora_max_capacity                   = 4
lambda_reserved_concurrency_processor = 10

# Alarms
alarm_email = ""
