# Projeto 6 — Pipeline GitOps com GitHub Actions
#
# O que este projeto cria na AWS (pasta infra/):
#   - Um bucket S3 seguro para artefatos, seguindo as boas práticas:
#       * versionamento ligado
#       * criptografia com chave KMS própria (rotação automática anual)
#       * acesso público totalmente bloqueado
#       * regra de ciclo de vida (versões antigas expiram em 90 dias)
#
# O diferencial deste projeto NÃO é o bucket: é o PROCESSO. Nada é aplicado
# na mão — o GitHub Actions roda o pipeline de Terraform:
#   - Pull Request  -> fmt, init, validate e plan (revisão antes do merge)
#   - Push na main  -> apply automático (GitOps: o Git é a fonte da verdade)
#
# A autenticação com a AWS é feita por OIDC (sem access key guardada):
# o workflow assume uma IAM Role temporária via secrets.AWS_ROLE_ARN.
# O passo a passo completo de configuração está no README.md.
#
# Uso local (opcional, para estudo):
#   cd infra
#   terraform init
#   terraform plan
#   terraform apply
#   terraform destroy   # para remover tudo e não gerar custos

terraform {
  required_version = ">= 1.2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend remoto: guarde o state num bucket S3 (com lock via DynamoDB)
  # para o pipeline e o time compartilharem o mesmo estado.
  # 1) Crie o bucket de state e a tabela de lock UMA vez (console ou CLI);
  # 2) descomente o bloco abaixo trocando os valores;
  # 3) rode: terraform init -migrate-state
  #
  # backend "s3" {
  #   bucket         = "MEU-BUCKET-DE-STATE"
  #   key            = "pipeline-gitops/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-lock"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto    = var.project_name
      Ambiente   = "workshop"
      Gerenciado = "Terraform"
    }
  }
}

# ID da conta atual: usado para deixar o nome do bucket único no mundo
data "aws_caller_identity" "atual" {}

# --- Chave KMS própria para o bucket (rotação automática anual) ---

resource "aws_kms_key" "s3" {
  description             = "Chave KMS do bucket de artefatos do projeto ${var.project_name}"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  # Política explícita da chave: a conta dona administra a chave via IAM
  # (política padrão recomendada pela AWS) e o serviço S3 pode usá-la
  # para criptografar/descriptografar os objetos do bucket.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "PermitirAdministracaoPelaConta"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.atual.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "PermitirUsoPeloS3"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-kms-s3"
  }
}

resource "aws_kms_alias" "s3" {
  name          = "alias/${var.project_name}-s3"
  target_key_id = aws_kms_key.s3.key_id
}

# --- Bucket S3 seguro ---

resource "aws_s3_bucket" "artefatos" {
  #checkov:skip=CKV_AWS_18: Bucket de access logs separado fora do escopo do workshop; o versionamento + KMS já cobrem a auditoria básica da demonstração.
  #checkov:skip=CKV_AWS_144: Replicação entre regiões (CRR) fora do escopo do workshop (dobraria o custo); recomendada para dados críticos em produção.
  #checkov:skip=CKV2_AWS_62: Notificações de eventos do S3 fora do escopo: nenhum consumidor de eventos neste projeto.
  bucket = "${var.project_name}-artefatos-${data.aws_caller_identity.atual.account_id}"

  tags = {
    Name = "${var.project_name}-artefatos"
  }
}

resource "aws_s3_bucket_versioning" "artefatos" {
  bucket = aws_s3_bucket.artefatos.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artefatos" {
  bucket = aws_s3_bucket.artefatos.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.s3.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "artefatos" {
  bucket = aws_s3_bucket.artefatos.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artefatos" {
  bucket = aws_s3_bucket.artefatos.id

  # Versões antigas dos objetos expiram depois de 90 dias
  rule {
    id     = "expirar-versoes-antigas"
    status = "Enabled"

    # filter vazio = a regra vale para todos os objetos do bucket
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }

  # Uploads multipart incompletos são abortados em 7 dias (evita custo oculto)
  rule {
    id     = "abortar-multipart-incompleto"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
