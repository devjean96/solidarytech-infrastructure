#!/usr/bin/env bash
set -euo pipefail

account_id=${1:?Uso: scripts/destroy-personal-demo.sh ID_DA_CONTA [REGIAO]}
region=${2:-us-east-2}
if ! [[ "$account_id" =~ ^[0-9]{12}$ && "$region" =~ ^[a-z]{2}(-[a-z]+)+-[0-9]+$ ]]; then
  echo "Informe um ID de conta e uma região AWS válidos." >&2
  exit 1
fi

export AWS_PAGER=""
active_account=$(aws sts get-caller-identity --region "$region" --query Account --output text)
if [[ "$active_account" != "$account_id" ]]; then
  echo "A sessão AWS ativa não pertence à conta de destino." >&2
  exit 1
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
runtime="$root/environments/personal-demo"
bucket="solidarytech-personal-state-$account_id-$region"
cluster="solidarytech-personal-demo-eks"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

# Verifica recursos criados por controladores antes de remover o cluster.
if result=$(aws eks describe-cluster --name "$cluster" --region "$region" --query cluster.name --output text 2>&1); then
  config="$work_dir/kubeconfig"
  aws eks update-kubeconfig --region "$region" --name "$cluster" --kubeconfig "$config"
  k8=(kubectl --kubeconfig "$config" --request-timeout=20s)
  if ! "${k8[@]}" get services,ingresses,persistentvolumeclaims --all-namespaces -o json \
    | jq -e '[.items[] | select(.kind != "Service" or .spec.type == "LoadBalancer")] | length == 0' >/dev/null; then
    echo "Verifique Ingresses, Services LoadBalancer e PVCs. Retire esses recursos pelo fluxo GitOps e aguarde a limpeza na AWS." >&2
    exit 1
  fi
  if ! "${k8[@]}" get persistentvolumes -o json | jq -e '.items | length == 0' >/dev/null; then
    echo "Ainda existem volumes persistentes. Confirme a política de retenção de cada volume antes do teardown." >&2
    exit 1
  fi
elif [[ "$result" != *ResourceNotFoundException* ]]; then
  printf '%s\n' "$result" >&2
  exit 1
fi

backend="$work_dir/backend.hcl"
printf 'bucket = "%s"\nregion = "%s"\nallowed_account_ids = ["%s"]\n' \
  "$bucket" "$region" "$account_id" > "$backend"
terraform -chdir="$runtime" init -reconfigure -input=false -backend-config="$backend"
terraform -chdir="$runtime" plan -destroy -input=false \
  -var="aws_account_id=$account_id" -var="aws_region=$region" -out="$work_dir/destroy.tfplan"

expected="destruir $account_id $region"
printf 'O plano remove o runtime e os dados de teste. Para aplicar, digite "%s": ' "$expected"
read -r confirmation
if [[ "$confirmation" != "$expected" ]]; then
  echo "Teardown cancelado." >&2
  exit 1
fi

terraform -chdir="$runtime" apply -input=false "$work_dir/destroy.tfplan"
