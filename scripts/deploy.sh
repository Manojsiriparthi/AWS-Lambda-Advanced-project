#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export AWS_PAGER=""

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$ROOT/infra/envs/prod"
BACKEND_CONFIG="$TF_DIR/backend.hcl"
AWS_REGION="${AWS_REGION:-us-east-1}"
TF_STATE_BUCKET="${TF_STATE_BUCKET:-devops-class-manoj}"
TF_STATE_REGION="${TF_STATE_REGION:-}"
PLAN_ONLY=0

usage() {
  cat <<'EOF'
Deploy the FraudLens infrastructure, Lambda packages, and frontend.

Usage:
  bash scripts/deploy.sh [--plan-only]

Options:
  --plan-only  Build Lambda packages and validate/plan Terraform without
               applying application infrastructure or deploying the frontend.
  -h, --help   Show this help.

Environment:
  AWS_PROFILE       Optional AWS CLI profile.
  AWS_REGION        Primary AWS region (default: us-east-1).
  TF_STATE_BUCKET   Backend bucket (default: devops-class-manoj).
  TF_STATE_REGION   Backend bucket region when backend.hcl is first generated.
  Backend config    infra/envs/prod/backend.hcl is used when present.

Requirements:
  AWS credentials with access to the target account, Node.js 22.12+, and Python 3
  with pip. Missing AWS CLI v2 or Terraform >= 1.11.0 are installed by the
  companion install-aws-tools.sh script.
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "$1 is required. Install it and rerun this script."
}

ensure_node() {
  require_command node
  require_command npm

  local output major minor
  output="$(node --version)"
  [[ "$output" =~ ^v([0-9]+)\.([0-9]+)\. ]] || die "Could not parse Node.js version: $output"
  major="${BASH_REMATCH[1]}"
  minor="${BASH_REMATCH[2]}"
  (( major > 22 || (major == 22 && minor >= 12) )) ||
    die "Node.js 22.12 or newer is required by Vite; found $output."
  printf 'Node.js: %s\n' "$output"
}

ensure_python() {
  require_command python3
  python3 -m pip --version >/dev/null 2>&1 ||
    die "Python 3 pip is unavailable. Run bash scripts/install-aws-tools.sh, then retry."
  printf 'Python: %s\n' "$(python3 --version)"
}

ensure_state_bucket() {
  local account_id create_output configured_bucket configured_region
  account_id="$(aws sts get-caller-identity --query Account --output text)"
  [[ "$account_id" =~ ^[0-9]{12}$ ]] ||
    die "Could not determine the authenticated AWS account ID."

  if [[ -f "$BACKEND_CONFIG" ]]; then
    configured_bucket="$(sed -nE 's/^[[:space:]]*bucket[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$BACKEND_CONFIG" | head -n 1)"
    configured_region="$(sed -nE 's/^[[:space:]]*region[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$BACKEND_CONFIG" | head -n 1)"
    [[ -n "$configured_bucket" && -n "$configured_region" ]] ||
      die "$BACKEND_CONFIG must define quoted bucket and region values."
    [[ "$configured_bucket" != *REPLACE* ]] ||
      die "Replace the placeholder bucket in $BACKEND_CONFIG before deploying."
    [[ -z "$TF_STATE_BUCKET" || "$TF_STATE_BUCKET" == "$configured_bucket" ]] ||
      die "Backend bucket in $BACKEND_CONFIG differs from TF_STATE_BUCKET ($TF_STATE_BUCKET). Update it to the existing state bucket before deploying."
    [[ -z "$TF_STATE_REGION" || "$TF_STATE_REGION" == "$configured_region" ]] ||
      die "TF_STATE_REGION differs from $BACKEND_CONFIG. Update the backend file or unset TF_STATE_REGION."
    TF_STATE_BUCKET="$configured_bucket"
    TF_STATE_REGION="$configured_region"
  else
    TF_STATE_BUCKET="${TF_STATE_BUCKET:-devops-class-manoj}"
    TF_STATE_REGION="${TF_STATE_REGION:-$AWS_REGION}"
    cat >"$BACKEND_CONFIG" <<EOF
bucket = "$TF_STATE_BUCKET"
region = "$TF_STATE_REGION"
EOF
  fi

  printf 'Terraform state bucket: %s (%s)\n' "$TF_STATE_BUCKET" "$TF_STATE_REGION"

  if ! aws s3api head-bucket \
    --bucket "$TF_STATE_BUCKET" \
    --region "$TF_STATE_REGION" >/dev/null 2>&1; then
    printf 'Creating Terraform state bucket %s...\n' "$TF_STATE_BUCKET"
    if [[ "$TF_STATE_REGION" == "us-east-1" ]]; then
      create_output="$(aws s3api create-bucket \
        --bucket "$TF_STATE_BUCKET" \
        --region "$TF_STATE_REGION")" ||
        die "Could not create the state bucket. Check its name, region, account, and AWS permissions."
    else
      create_output="$(aws s3api create-bucket \
        --bucket "$TF_STATE_BUCKET" \
        --region "$TF_STATE_REGION" \
        --create-bucket-configuration "LocationConstraint=$TF_STATE_REGION")" ||
        die "Could not create the state bucket. Check its name, region, account, and AWS permissions."
    fi
    printf '%s\n' "$create_output"
  fi

  aws s3api put-bucket-versioning \
    --bucket "$TF_STATE_BUCKET" \
    --region "$TF_STATE_REGION" \
    --versioning-configuration Status=Enabled
  aws s3api put-public-access-block \
    --bucket "$TF_STATE_BUCKET" \
    --region "$TF_STATE_REGION" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-encryption \
    --bucket "$TF_STATE_BUCKET" \
    --region "$TF_STATE_REGION" \
    --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws s3api put-bucket-ownership-controls \
    --bucket "$TF_STATE_BUCKET" \
    --region "$TF_STATE_REGION" \
    --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
}

run_terraform() {
  terraform -chdir="$TF_DIR" "$@"
}

for argument in "$@"; do
  case "$argument" in
    --plan-only) PLAN_ONLY=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "Unknown option: $argument" ;;
  esac
done

printf '==> Installing/checking AWS CLI and Terraform\n'
bash "$ROOT/scripts/install-aws-tools.sh"

printf '\n==> Checking deployment prerequisites\n'
ensure_python
ensure_node

printf '\n==> Checking AWS credentials\n'
aws sts get-caller-identity --output table

printf '\n==> Checking frontend dependencies, tests, audit, and production build\n'
(
  cd "$ROOT/web-ui"
  npm ci
  npm test --if-present
  npm audit --audit-level=high
  VITE_USE_MOCKS=false \
    VITE_AWS_REGION="$AWS_REGION" \
    VITE_API_BASE_URL="https://build-check.invalid" \
    VITE_COGNITO_USER_POOL_ID="build-check" \
    VITE_COGNITO_CLIENT_ID="build-check" \
    npm run build
)

lambda_build_dir="$(mktemp -d "${TMPDIR:-/tmp}/fraudlens-lambdas.XXXXXX")"
plan_dir="$(mktemp -d "${TMPDIR:-/tmp}/fraudlens-plan.XXXXXX")"
trap 'rm -rf -- "$lambda_build_dir" "$plan_dir"' EXIT
plan_file="$plan_dir/tfplan"

printf '\n==> Preparing Lambda deployment packages\n'
LAMBDA_BUILD_ROOT="$lambda_build_dir" bash "$ROOT/scripts/make-lambda-zips.sh"

printf '\n==> Checking Terraform formatting\n'
terraform fmt -check -recursive "$ROOT/infra"

printf '\n==> Preparing remote Terraform state\n'
ensure_state_bucket

printf '\n==> Initializing and validating Terraform\n'
run_terraform init -reconfigure -input=false \
  -backend-config="$BACKEND_CONFIG"
run_terraform validate -no-color

printf '\n==> Planning infrastructure\n'
run_terraform plan -input=false -no-color \
  -var-file=prod.tfvars \
  -var="region=$AWS_REGION" \
  -var="source_root=$lambda_build_dir" \
  -out="$plan_file"

if ((PLAN_ONLY)); then
  printf '\nPlan-only run complete. Application infrastructure and frontend were not changed; the Terraform state bucket may have been created or configured.\n'
  exit 0
fi

if [[ ! -t 0 ]]; then
  die "Interactive approval is required before applying production infrastructure. Run this script in a terminal or use the GitHub Actions workflow."
fi

printf '\nThis plan may create billable AWS resources. Type APPLY to continue: '
read -r approval
[[ "$approval" == "APPLY" ]] || die "Apply was not confirmed. No infrastructure changes were made."

printf '\n==> Applying infrastructure\n'
run_terraform apply -input=false "$plan_file"

printf '\n==> Reading deployment outputs\n'
web_bucket="$(run_terraform output -raw web_bucket_name)"
distribution_id="$(run_terraform output -raw cloudfront_distribution_id)"
cloudfront_url="$(run_terraform output -raw cloudfront_url)"
cognito_url="$(run_terraform output -raw cognito_hosted_ui_url)"
api_url="$(run_terraform output -raw api_endpoint)"
user_pool_id="$(run_terraform output -raw cognito_user_pool_id)"
client_id="$(run_terraform output -raw cognito_client_id)"

printf '\n==> Building frontend with deployed service configuration\n'
(
  cd "$ROOT/web-ui"
  VITE_USE_MOCKS=false \
    VITE_AWS_REGION="$AWS_REGION" \
    VITE_API_BASE_URL="$api_url" \
    VITE_COGNITO_USER_POOL_ID="$user_pool_id" \
    VITE_COGNITO_CLIENT_ID="$client_id" \
    npm run build
)

printf '\n==> Deploying frontend to S3 and refreshing CloudFront\n'
aws s3 sync "$ROOT/web-ui/dist" "s3://$web_bucket" --delete --region "$AWS_REGION"
aws cloudfront create-invalidation \
  --distribution-id "$distribution_id" \
  --paths "/*"

printf '\nDeployment complete.\n'
printf 'Frontend:          %s\n' "$cloudfront_url"
printf 'Cognito Hosted UI: %s\n' "$cognito_url"
printf 'API endpoint:      %s\n' "$api_url"

if [[ ! -f "$ROOT/db-init.sql" && ! -f "$TF_DIR/db-init.sql" ]]; then
  printf '\nWARNING: No db-init.sql is present. Terraform creates Aurora, but the application database schema must be initialized separately before database-backed API routes will work.\n' >&2
fi
