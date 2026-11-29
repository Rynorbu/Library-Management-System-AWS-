# RDS PostgreSQL 16 in the private DB subnets.
# Credentials: a Terraform-generated password stored in Secrets Manager as
#   { username, password, host, port, dbname }
# which is exactly what server/src/db/index.js reads via DB_SECRET_ARN.
# (A Terraform-owned secret avoids the 7-day automatic rotation of RDS-managed secrets,
#  which the app does not yet handle; see improvement.md C1.)

resource "random_password" "db" {
  length  = 32
  special = false # URL-safe: also used in DATABASE_READ_URL
}

resource "aws_db_subnet_group" "main" {
  name       = "${local.name}-db"
  subnet_ids = aws_subnet.db[*].id
  tags       = { Name = "${local.name}-db" }
}

resource "aws_db_instance" "primary" {
  identifier     = "${local.name}-db"
  engine         = "postgres"
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class

  db_name  = local.db_name
  username = "library_admin"
  password = random_password.db.result

  allocated_storage     = 20
  max_allocated_storage = 0
  storage_type          = "gp3"
  storage_encrypted     = true

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  availability_zone      = var.db_multi_az ? null : var.azs[0]
  multi_az               = var.db_multi_az

  backup_retention_period    = var.db_backup_retention_days # >= 1 is also required for the read replica
  auto_minor_version_upgrade = true
  deletion_protection        = false # student project: on in production
  skip_final_snapshot        = true
  apply_immediately          = true

  tags = { Name = "${local.name}-db" }
}

resource "aws_db_instance" "replica" {
  count                  = var.enable_read_replica ? 1 : 0
  identifier             = "${local.name}-db-replica"
  replicate_source_db    = aws_db_instance.primary.identifier
  instance_class         = var.db_instance_class
  storage_encrypted      = true
  vpc_security_group_ids = [aws_security_group.db.id]
  availability_zone      = var.azs[1]
  publicly_accessible    = false
  skip_final_snapshot    = true
  apply_immediately      = true
  tags                   = { Name = "${local.name}-db-replica" }
}

resource "aws_secretsmanager_secret" "db" {
  name                    = "${local.name}/db"
  description             = "RDS credentials for the CST Library app"
  recovery_window_in_days = 0 # allows terraform destroy + re-apply with the same name
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({
    engine   = "postgres"
    username = aws_db_instance.primary.username
    password = random_password.db.result
    host     = aws_db_instance.primary.address
    port     = aws_db_instance.primary.port
    dbname   = aws_db_instance.primary.db_name
  })
}

# ---------------- ElastiCache (Valkey) catalogue cache: demo week ----------------
resource "aws_elasticache_subnet_group" "main" {
  count      = var.enable_elasticache ? 1 : 0
  name       = "${local.name}-cache"
  subnet_ids = aws_subnet.app[*].id
}

resource "aws_elasticache_replication_group" "cache" {
  count                       = var.enable_elasticache ? 1 : 0
  replication_group_id        = "${local.name}-cache"
  description                 = "Catalogue cache (app falls back to memory if unavailable)"
  engine                      = "valkey"
  engine_version              = "8.0"
  node_type                   = "cache.t4g.micro"
  num_cache_clusters          = 1
  port                        = 6379
  subnet_group_name           = aws_elasticache_subnet_group.main[0].name
  security_group_ids          = [aws_security_group.cache.id]
  preferred_cache_cluster_azs = [var.azs[0]]
  transit_encryption_enabled  = true
  at_rest_encryption_enabled  = true
  automatic_failover_enabled  = false
  apply_immediately           = true
}
