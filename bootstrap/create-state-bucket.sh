#!/usr/bin/env bash
set -euo pipefail

account_id=${1:?Uso: bootstrap/create-state-bucket.sh ID_DA_CONTA [REGIAO]}
region=${2:-us-east-2}
if ! [[ "$account_id" =~ ^[0-9]{12}$ ]]; then
  echo "Informe o ID AWS de 12 algarismos." >&2
  exit 1
fi

export AWS_PAGER=""
active_account=$(aws sts get-caller-identity --region "$region" --query Account --output text)
if [[ "$active_account" != "$account_id" ]]; then
  echo "A sessão AWS ativa não pertence à conta do ambiente." >&2
  exit 1
fi

bucket="solidarytech-personal-state-$account_id-$region"
bucket_args=(--bucket "$bucket" --region "$region")
owner_args=(--expected-bucket-owner "$account_id")
if bucket_check=$(aws s3api head-bucket "${bucket_args[@]}" "${owner_args[@]}" 2>&1); then
  location=$(aws s3api get-bucket-location "${bucket_args[@]}" "${owner_args[@]}" --query LocationConstraint --output text)
  if [[ "$location" == None ]]; then location=us-east-1; fi
  if [[ "$location" == EU ]]; then location=eu-west-1; fi
  if [[ "$location" != "$region" ]]; then
    echo "O bucket existente está na região $location. Use essa região para o backend." >&2
    exit 1
  fi
else
  case "$bucket_check" in
    *'(404)'*|*'(NotFound)'*) ;;
    *) printf '%s\n' "$bucket_check" >&2; exit 1 ;;
  esac
  if [[ "$region" == us-east-1 ]]; then
    aws s3api create-bucket "${bucket_args[@]}" >/dev/null
  else
    aws s3api create-bucket "${bucket_args[@]}" \
      --create-bucket-configuration "LocationConstraint=$region" >/dev/null
  fi
  aws s3api wait bucket-exists "${bucket_args[@]}" "${owner_args[@]}"
fi

aws s3api put-public-access-block "${bucket_args[@]}" "${owner_args[@]}" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-ownership-controls "${bucket_args[@]}" "${owner_args[@]}" \
  --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
aws s3api put-bucket-versioning "${bucket_args[@]}" "${owner_args[@]}" \
  --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption "${bucket_args[@]}" "${owner_args[@]}" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-bucket-policy "${bucket_args[@]}" "${owner_args[@]}" --policy file:///dev/stdin <<POLICY
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "DenyInsecureTransport",
    "Effect": "Deny",
    "Principal": "*",
    "Action": "s3:*",
    "Resource": ["arn:aws:s3:::$bucket", "arn:aws:s3:::$bucket/*"],
    "Condition": {"Bool": {"aws:SecureTransport": "false"}}
  }]
}
POLICY

printf 'bucket              = "%s"\nregion              = "%s"\nallowed_account_ids = ["%s"]\n' "$bucket" "$region" "$account_id"
