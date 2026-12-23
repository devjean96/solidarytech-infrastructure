# SolidaryTech Infrastructure

A branch `main` configura a conta AWS pessoal para ensaios e demonstrações temporárias. A branch `feat/aws-academy` preserva a configuração do laboratório com `LabRole`. O desenho segue a separação de perfis do [ToggleMaster](https://github.com/devjean96/togglemaster-infrastructure/tree/feat/aws-temporary-demo).

Na conta pessoal, a região padrão é `us-east-2`. O bucket de state tem nome exclusivo para conta pessoal, conta e região. A configuração aplica `Project=SolidaryTech`, `Environment=Production` e `CostCenter=NGO-Core` para a entrega do challenge. Use dados sintéticos neste ambiente.

| State | Recursos | Ciclo |
| --- | --- | --- |
| `environments/personal-base` | ECR com três repositórios imutáveis e segredos de aplicação no Secrets Manager | Mantidos entre sessões |
| `environments/personal-demo` | VPC, NAT, EKS, IAM do cluster e dos workloads, dois RDS PostgreSQL, DynamoDB e SQS com DLQ | Criados para cada janela de teste |

O bucket S3 do backend tem versionamento e locking nativo. Ele é criado pelo bootstrap e fica fora dos dois states. O custo do runtime inclui o plano de controle EKS, nós, NAT e bancos pelo período em que estiverem ativos. Entre sessões, continuam aplicáveis os custos do armazenamento e dos segredos que você decidir manter.

## Preparar a conta pessoal

Use Terraform 1.10 ou superior, AWS CLI v2, Python 3, kubectl compatível com o cluster e jq. Use uma sessão AWS da conta pessoal com permissão para criar roles IAM, o provedor OIDC e os recursos dos dois states. A conta precisa oferecer os serviços na região escolhida. Confirme o ID retornado pela sessão antes de executar o bootstrap.

```bash
export TF_VAR_aws_account_id=123456789012
export TF_VAR_aws_region=us-east-2

backend=$(bootstrap/create-state-bucket.sh "$TF_VAR_aws_account_id" "$TF_VAR_aws_region") &&
  printf '%s\n' "$backend" |
  tee environments/personal-base/backend.hcl environments/personal-demo/backend.hcl >/dev/null
```

Os dois arquivos de backend referenciam o mesmo bucket com chaves S3 diferentes. Use os exemplos da branch atual. Se a API do EKS for administrada de fora da VPC, configure `eks_public_access_cidrs` no `terraform.tfvars` do runtime com os IPs autorizados, como `["203.0.113.10/32"]` ajustado ao IP real. A lista vazia usa o endpoint privado.

## Criar a base uma vez

```bash
terraform -chdir=environments/personal-base init -backend-config=backend.hcl
terraform -chdir=environments/personal-base plan -out=base.tfplan
terraform -chdir=environments/personal-base apply base.tfplan
terraform -chdir=environments/personal-base output ecr_repository_urls
```

Configure a variável `AWS_REGION` dos workflows dos três serviços para a mesma região. Use credenciais da conta pessoal com acesso ao ECR. Os nomes padrão de repositório já coincidem com os workflows existentes, e as imagens por SHA sobrevivem aos ciclos do runtime.

## Subir o runtime para o ensaio

```bash
terraform -chdir=environments/personal-demo init -backend-config=backend.hcl
terraform -chdir=environments/personal-demo plan -out=demo.tfplan
terraform -chdir=environments/personal-demo apply demo.tfplan
python3 scripts/configure-workloads.py
```

O bootstrap cria o namespace `solidarytech-personal-demo`, inicializa os schemas PostgreSQL e cria as roles SQL de aplicação. O RDS gerencia os segredos administrativos. Os segredos de aplicação ficam na base persistente, e o bootstrap aplica as credenciais existentes ao novo banco quando o runtime é recriado.

| Serviço | Valores no Kubernetes | Identidade |
| --- | --- | --- |
| NGO | `DATABASE_URL` no Secret `ngo-service-db` | Role SQL com leitura e inserção |
| Donation | `DATABASE_URL` no Secret `donation-service-db` e `AWS_SQS_URL` e `AWS_REGION` no ConfigMap `solidarytech-runtime` | `serviceAccountName: donation-service` para publicar na fila |
| Volunteer | `AWS_DYNAMODB_TABLE` e `AWS_REGION` no ConfigMap `solidarytech-runtime` | `serviceAccountName: volunteer-service` para gravar e consultar a tabela |

Os manifestos GitOps devem usar essas ServiceAccounts. O Terraform cria roles IAM separadas para o EKS e os nós, e as roles IRSA dos serviços têm escopo por recurso. Deixe a cadeia de credenciais dos SDKs usar o token IRSA, sem injetar chaves estáticas nos pods. A configuração é compatível com as versões atuais dos SDKs dos serviços. [Requisitos dos SDKs para IRSA](https://docs.aws.amazon.com/eks/latest/userguide/iam-roles-for-service-accounts-minimum-sdk.html)

## Encerrar a janela de teste

Retire pelo fluxo GitOps os recursos que podem criar infraestrutura fora do state, como Ingress, Services LoadBalancer e PVCs. Aguarde a limpeza do controlador na AWS. Se precisar dos dados para um teste de DR, faça e verifique o backup antes do teardown. O runtime foi configurado para excluir os bancos de teste sem snapshot final automático.

```bash
scripts/destroy-personal-demo.sh "$TF_VAR_aws_account_id" "$TF_VAR_aws_region"
```

O script verifica a conta do STS, consulta o cluster, gera o plano de destruição e exige confirmação com a conta e a região. Ele aplica somente o state do runtime. O bucket do state, ECR e segredos de aplicação ficam disponíveis para a próxima sessão.

## Validar localmente

Em um checkout sem backend remoto inicializado:

```bash
terraform fmt -check -recursive
for root in environments/personal-base environments/personal-demo; do
  terraform -chdir="$root" init -backend=false
  terraform -chdir="$root" validate
  terraform -chdir="$root" test
done
```

Os testes de Terraform usam o provider AWS simulado.
