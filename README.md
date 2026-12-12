# Projeto 6 — Pipeline GitOps com GitHub Actions

Este projeto mostra o **processo profissional** de infraestrutura como
código: ninguém roda `terraform apply` na mão. O repositório Git é a fonte
da verdade (**GitOps**) e o GitHub Actions executa o pipeline:

- **Pull Request** → `terraform fmt`, `init`, `validate` e `plan`
  (revisão do que vai mudar, antes do merge)
- **Push na `main`** → `terraform apply` automático

A infraestrutura de exemplo (pasta `infra/`) é um **bucket S3 seguro**:
versionamento ligado, criptografia com chave KMS própria (rotação anual),
acesso público totalmente bloqueado e ciclo de vida configurado.

## Estrutura

```
pipeline-gitops-github-actions/
├── README.md
├── infra/
│   ├── main.tf       # S3 seguro + KMS (e o bloco de backend comentado)
│   ├── variables.tf
│   └── outputs.tf
└── .github/workflows/
    └── terraform.yml # plan em PR, apply em push na main
```

## Autenticação na AWS sem access key: OIDC

Guardar `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` em secret é o jeito
antigo (e arriscado). O jeito moderno é **OIDC**: o GitHub Actions pede um
token de curta duração e **assume uma IAM Role** na AWS. Nada de credencial
permanente guardada.

### Configuração (uma única vez)

1. **Na AWS**, crie um provedor OIDC para o GitHub:
   IAM → Identity providers → `token.actions.githubusercontent.com`
   (audience `sts.amazonaws.com`).
2. Crie uma **IAM Role** que esse provedor pode assumir, com uma trust
   policy restrita ao seu repositório (`repo:SEU-USUARIO/SEU-REPO:ref:refs/heads/main`
   e `repo:SEU-USUARIO/SEU-REPO:pull_request`), e anexe as permissões que o
   Terraform precisa (no laboratório, acesso aos serviços usados; em
   produção, restrinja ao mínimo).
3. **No GitHub**, em Settings → Secrets and variables → Actions, crie o
   secret **`AWS_ROLE_ARN`** com o ARN da role criada.
4. Pronto: o workflow usa `aws-actions/configure-aws-credentials` com
   `role-to-assume: ${{ secrets.AWS_ROLE_ARN }}` e a permissão
   `id-token: write` para pedir o token.

> Nenhuma credencial real fica no código nem nos arquivos do repositório —
> só a referência ao secret.

## State remoto (backend S3)

State local não funciona em pipeline: cada runner é uma máquina nova.
Antes de usar o pipeline de verdade:

1. Crie um bucket S3 para o state e uma tabela DynamoDB chamada
   `terraform-lock` (chave primária `LockID`, tipo string) — uma única vez,
   pelo console ou CLI.
2. Em `infra/main.tf`, descomente o bloco `backend "s3"` e ajuste os
   valores (o arquivo traz o bloco pronto e comentado, com instruções).
3. Rode `terraform init -migrate-state` localmente uma vez.

## Pré-requisitos (uso local, opcional)

- AWS CLI configurado com uma conta (`aws configure`)
- Terraform >= 1.2.0 instalado

## Como usar localmente (para estudo)

```bash
cd infra
terraform init
terraform plan
terraform apply
```

## Personalizar

| Variável       | Padrão                 | Descrição                    |
| -------------- | ---------------------- | ---------------------------- |
| `aws_region`   | `us-east-1`            | Região da AWS                |
| `project_name` | `workshop-mauro-gitops`| Prefixo dos nomes e das tags |

## Custos estimados

- **GitHub Actions**: gratuito para repositórios públicos; em repositórios
  privados, o plano gratuito inclui 2.000 minutos/mês.
- **S3**: centavos por GB armazenado; bucket vazio de laboratório ≈ US$ 0.
- **KMS**: US$ 1/mês por chave + centavos por uso — é o único custo fixo
  deste projeto enquanto ele existir.
- **DynamoDB da tabela de lock** (se criar): modo sob demanda, centavos.
- Rode `terraform destroy` ao terminar (e apague a chave KMS agendada se
  não for mais usar).

## O que este projeto demonstra

GitOps na prática (PR = plan, merge = apply), autenticação OIDC sem
credencial permanente, state remoto com lock, S3 endurecido (KMS,
versionamento, bloqueio de acesso público, ciclo de vida) e pipeline com
permissões mínimas (`contents: read` + `id-token: write`).

## Remover tudo

```bash
cd infra
terraform destroy
```


---

© 2026 Vinícius Almendanha de Souza / Forja Tech — Todos os Direitos Reservados. Este repositório é uma demonstração de portfólio. O produto completo — pacote organizado com os projetos, guia prático e licença de uso para projetos próprios e de clientes — é o kit "Terraform AWS na Prática", disponível nas lojas oficiais. É proibida a revenda ou redistribuição do kit.
