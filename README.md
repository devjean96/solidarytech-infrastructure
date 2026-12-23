# SolidaryTech Infrastructure

Terraform do ambiente `homolog`, adaptado do [ToggleMaster Infrastructure](https://github.com/devjean96/togglemaster-infrastructure). O ambiente usa `us-east-1` e a `LabRole` existente por padrão. Confirme na conta do laboratório que as roles usadas pelo EKS permitem a criação do cluster, o registro dos nós e a leitura de imagens do ECR. Os parâmetros `eks_cluster_role_arn` e `eks_node_role_arn` aceitam roles existentes distintas.

| Módulo | Recursos |
| --- | --- |
| `networking` | VPC em duas zonas, sub-redes públicas, privadas e isoladas para banco. Um NAT Gateway fornece saída aos nós privados. |
| `eks` | Cluster EKS 1.35, Managed Node Group com dois nós x86_64 e add-ons CoreDNS, VPC CNI e kube-proxy. Logs do plano de controle têm retenção de 14 dias. |
| `ecr` | Três repositórios com os nomes esperados pelos workflows, tags imutáveis, varredura no push e retenção das imagens com tag. |
| `rds` | Duas instâncias PostgreSQL 17 criptografadas, uma para ONG e outra para doação. Backups por sete dias e porta 5432 restrita ao grupo de segurança dos nós. |
| `dynamodb` | Tabela on-demand de voluntários com chave `volunteer_id` do tipo string e recuperação point-in-time. |
| `sqs` | Fila padrão de eventos de doação com criptografia SSE-SQS, long polling e DLQ. O endpoint da fila é entregue em `AWS_SQS_URL`. |
| `workload-secrets` | Segredos do Secrets Manager para as roles SQL das aplicações. O RDS gerencia os segredos administrativos separadamente. |

Os principais custos recorrentes incluem o EKS, os nós EC2, o NAT Gateway e as duas instâncias RDS. O desenho de homologação usa um NAT e bancos Single-AZ. `postgres_multi_az` permite habilitar Multi-AZ quando necessário.

## Preparar o backend e o ambiente

Use Terraform 1.10 ou superior, AWS CLI v2, Python 3 e kubectl. Autentique a CLI na conta AWS de destino. O bootstrap do bucket usa a CLI e as configurações do S3, seguindo a abordagem da referência para o AWS Academy. A conta informada é verificada antes das mudanças.

Na raiz do repositório, substitua o ID de exemplo pelo ID da conta de homologação.

```bash
export SOLIDARYTECH_AWS_ACCOUNT_ID=123456789012
bootstrap/create-state-bucket.sh "$SOLIDARYTECH_AWS_ACCOUNT_ID" us-east-1 \
  > environments/homolog/backend.hcl
cp environments/homolog/terraform.tfvars.example environments/homolog/terraform.tfvars
```

Preencha `aws_account_id` no arquivo `terraform.tfvars` com o mesmo ID. O backend usa criptografia SSE-S3, versionamento, bloqueio de acesso público, HTTPS e locking nativo com `use_lockfile`. Acesso à API do EKS é privado por padrão. Para aplicar a configuração Kubernetes a partir de fora da VPC, inclua o IP de saída autorizado em `eks_public_access_cidrs`, por exemplo `["203.0.113.10/32"]`.

```bash
terraform -chdir=environments/homolog init -backend-config=backend.hcl
terraform -chdir=environments/homolog plan -out=homolog.tfplan
terraform -chdir=environments/homolog apply homolog.tfplan
```

O principal que cria o cluster recebe acesso administrativo inicial. Se a equipe usar uma role diferente no dia a dia, informe seu ARN IAM em `eks_admin_principal_arns`.

## Inicializar os bancos e os segredos dos serviços

Execute a etapa abaixo de um local com acesso à API do cluster. O script usa um kubeconfig temporário, aplica o schema SQL em um pod temporário e concede a cada role de aplicação apenas os privilégios de leitura e inserção necessários. As senhas das aplicações ficam no Secrets Manager e as URLs são projetadas no Kubernetes. Senhas e URLs de conexão ficam fora dos arquivos Terraform e dos outputs do state.

```bash
python3 scripts/configure-workloads.py
```

No AWS Academy, use `python3 scripts/configure-workloads.py --sync-aws-session` se os pods dependem das credenciais temporárias do laboratório. A opção copia somente a sessão temporária ativa para o Secret `aws-academy-credentials`. Após renovar a sessão e atualizar esse Secret, recrie os pods que leem as credenciais em variáveis de ambiente.

A configuração dos workloads usa o namespace `solidarytech-homolog`.

| Workload | Configuração no Kubernetes |
| --- | --- |
| NGO | `DATABASE_URL` do Secret `ngo-service-db` |
| Donation | `DATABASE_URL` do Secret `donation-service-db`, `AWS_SQS_URL` e `AWS_REGION` do ConfigMap `solidarytech-runtime` |
| Volunteer | `AWS_DYNAMODB_TABLE` e `AWS_REGION` do ConfigMap `solidarytech-runtime` |
| Donation e Volunteer no AWS Academy | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` e `AWS_SESSION_TOKEN` do Secret opcional `aws-academy-credentials` |

A identidade usada pelo Donation precisa enviar mensagens para a fila de eventos. A identidade do Volunteer precisa gravar e consultar a tabela de voluntários com as operações `PutItem` e `Scan`. Os workflows de imagem usam os repositórios retornados por `terraform output ecr_repository_urls` e as credenciais AWS dos respectivos repositórios GitHub.

## Validação local

```bash
terraform fmt -check -recursive
terraform -chdir=environments/homolog init -backend=false
terraform -chdir=environments/homolog validate
terraform -chdir=environments/homolog test
```

Os testes usam um provider AWS simulado e validam a topologia de homologação, o contrato de nomes dos repositórios e a restrição de acesso público à API do EKS. Use um diretório de trabalho separado da configuração de backend em uso para rodar os testes offline após inicializar o backend remoto.
