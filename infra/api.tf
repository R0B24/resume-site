# Visitor counter: CloudFront /api/* -> API Gateway (HTTP API) -> Lambda -> DynamoDB

resource "aws_dynamodb_table" "visits" {
  name                        = "resume-site-visits"
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "id"
  deletion_protection_enabled = true

  attribute {
    name = "id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }
}

data "archive_file" "counter" {
  type        = "zip"
  source_file = "${path.module}/lambda/visitor_counter.py"
  output_path = "${path.module}/.build/visitor_counter.zip"
}

resource "aws_cloudwatch_log_group" "counter" {
  name              = "/aws/lambda/resume-site-visitor-counter"
  retention_in_days = 14
}

resource "aws_iam_role" "counter" {
  name = "visitor-counter"
  path = "/resume-site/app/"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Least privilege: one action on one table, and writing to its own log group.
resource "aws_iam_role_policy" "counter" {
  name = "visitor-counter"
  role = aws_iam_role.counter.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:UpdateItem"]
        Resource = aws_dynamodb_table.visits.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.counter.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "counter" {
  function_name                  = "resume-site-visitor-counter"
  role                           = aws_iam_role.counter.arn
  runtime                        = "python3.13"
  architectures                  = ["arm64"]
  handler                        = "visitor_counter.handler"
  filename                       = data.archive_file.counter.output_path
  source_code_hash               = data.archive_file.counter.output_base64sha256
  memory_size                    = 128
  timeout                        = 3
  reserved_concurrent_executions = var.lambda_reserved_concurrency

  environment {
    variables = {
      TABLE_NAME    = aws_dynamodb_table.visits.name
      ORIGIN_SECRET = random_password.origin_verify.result
    }
  }

  depends_on = [aws_cloudwatch_log_group.counter, aws_iam_role_policy.counter]
}

resource "aws_apigatewayv2_api" "visits" {
  name          = "resume-site-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "counter" {
  api_id                 = aws_apigatewayv2_api.visits.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.counter.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "visits" {
  api_id    = aws_apigatewayv2_api.visits.id
  route_key = "POST /api/visits"
  target    = "integrations/${aws_apigatewayv2_integration.counter.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.visits.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 10
    throttling_rate_limit  = 5
  }
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.counter.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.visits.execution_arn}/*/*/api/visits"
}
