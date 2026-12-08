output "bucket_name" {
  description = "Nome do bucket S3 de artefatos criado pelo pipeline."
  value       = aws_s3_bucket.artefatos.bucket
}

output "bucket_arn" {
  description = "ARN do bucket S3 de artefatos."
  value       = aws_s3_bucket.artefatos.arn
}

output "kms_key_arn" {
  description = "ARN da chave KMS que criptografa o bucket."
  value       = aws_kms_key.s3.arn
}
