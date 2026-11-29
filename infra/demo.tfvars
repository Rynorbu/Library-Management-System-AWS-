# Demo-week upgrades (adds roughly $4-5/day). Apply 2-3 days before the presentation:
#   terraform apply -var-file=terraform.tfvars -var-file=demo.tfvars
# Go back to the cheaper setup afterwards with:
#   terraform apply -var-file=terraform.tfvars

db_multi_az                = true # synchronous standby in AZ-B, automatic failover
enable_read_replica        = false # async read replica: AWS Free plan accounts refuse it (InstanceQuotaExceeded); true needs a paid plan
enable_elasticache         = true # Valkey catalogue cache
enable_interface_endpoints = true # secretsmanager, sqs, logs, monitoring endpoints
enable_second_nat          = true # NAT in AZ-B too
