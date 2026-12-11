# Bedrock Knowledge Base that indexes the PDFs in s3://<artifacts>/kb/.
# Vectors are stored in S3 Vectors (cheap, serverless - no OpenSearch).
#
# After the first apply, and after you change any KB document, run the
# "kb_sync_command" output (manual - needs a Titan Embeddings quota) so the new
# documents are indexed.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  embedding_model_arn = "arn:${data.aws_partition.current.partition}:bedrock:${data.aws_region.current.region}::foundation-model/${var.embedding_model_id}"
}

# --- Vector storage ------------------------------------------------------------

resource "aws_s3vectors_vector_bucket" "kb" {
  vector_bucket_name = "${var.name}-vectors"
  force_destroy      = var.force_destroy
}

resource "aws_s3vectors_index" "kb" {
  vector_bucket_name = aws_s3vectors_vector_bucket.kb.vector_bucket_name
  index_name         = "kb-index"
  data_type          = "float32"
  dimension          = var.embedding_dimensions
  distance_metric    = "cosine"

  # Bedrock stores the chunk text and metadata in these keys. Marking them
  # non-filterable avoids the small size limit on filterable metadata.
  metadata_configuration {
    non_filterable_metadata_keys = ["AMAZON_BEDROCK_TEXT", "AMAZON_BEDROCK_METADATA"]
  }
}

# --- IAM role the knowledge base uses ---------------------------------------

resource "aws_iam_role" "kb" {
  name                 = "${var.name}-kb-role"
  permissions_boundary = var.permissions_boundary

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "kb" {
  name = "kb-access"
  role = aws_iam_role.kb.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Embed"
        Effect   = "Allow"
        Action   = ["bedrock:InvokeModel"]
        Resource = local.embedding_model_arn
      },
      {
        Sid      = "ReadDocuments"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${var.bucket_arn}/kb/*"
      },
      {
        Sid       = "ListDocuments"
        Effect    = "Allow"
        Action    = ["s3:ListBucket"]
        Resource  = var.bucket_arn
        Condition = { StringLike = { "s3:prefix" = ["kb/*"] } }
      },
      {
        Sid    = "VectorStore"
        Effect = "Allow"
        Action = [
          "s3vectors:GetIndex",
          "s3vectors:PutVectors",
          "s3vectors:GetVectors",
          "s3vectors:DeleteVectors",
          "s3vectors:QueryVectors",
        ]
        Resource = aws_s3vectors_index.kb.index_arn
      },
    ]
  })
}

# --- Knowledge base + its S3 data source ------------------------------------

resource "aws_bedrockagent_knowledge_base" "this" {
  name     = "${var.name}-kb"
  role_arn = aws_iam_role.kb.arn

  knowledge_base_configuration {
    type = "VECTOR"
    vector_knowledge_base_configuration {
      embedding_model_arn = local.embedding_model_arn
      embedding_model_configuration {
        bedrock_embedding_model_configuration {
          dimensions          = var.embedding_dimensions
          embedding_data_type = "FLOAT32"
        }
      }
    }
  }

  storage_configuration {
    type = "S3_VECTORS"
    s3_vectors_configuration {
      index_arn = aws_s3vectors_index.kb.index_arn
    }
  }

  # The role must have its permissions before the KB is created.
  depends_on = [aws_iam_role_policy.kb]
}

resource "aws_bedrockagent_data_source" "kb_docs" {
  name              = "${var.name}-kb-docs"
  knowledge_base_id = aws_bedrockagent_knowledge_base.this.id

  data_source_configuration {
    type = "S3"
    s3_configuration {
      bucket_arn         = var.bucket_arn
      inclusion_prefixes = ["kb/"] # only index the kb/ folder, not skills/
    }
  }
}
