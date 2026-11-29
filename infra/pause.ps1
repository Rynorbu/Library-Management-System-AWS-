# Pause the CST Library stack overnight (keeps all data, the URL and the configuration).
#
#   cd infra
#   .\pause.ps1
#
# What it does:
#   1. Scales the Elastic Beanstalk servers to 0 (no EC2 cost)
#   2. Terraform: removes the NAT Gateway + its Elastic IP, disables the 8 AM schedule
#   3. Stops the RDS database (storage and data are kept)
# Still billed while paused (~$1/day): load balancer, WAF, RDS storage, Secrets Manager, S3.
# Resume with .\resume.ps1

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$Region = 'ap-south-1'
$EnvName = 'cst-library-prod'
$DbId = 'library-db'

function Invoke-Aws {
    # Runs the AWS CLI and stops the script if it fails
    # This laptop's AWS CLI prints a harmless "File association not found" line on stderr, and
    # PowerShell 5.1 turns stderr into an error under 'Stop', so relax it for this call.
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & aws @args 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -notmatch 'File association not found' }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { throw "aws $($args -join ' ') failed:`n$out" }
    return $out
}

Write-Host "`n=== 1/3  Scaling the app servers to 0 ===" -ForegroundColor Cyan
$asg = Invoke-Aws elasticbeanstalk describe-environment-resources --environment-name $EnvName --region $Region `
    --query "EnvironmentResources.AutoScalingGroups[0].Name" --output text
$asg = "$asg".Trim()
if (-not $asg -or $asg -eq 'None') { throw "Could not find the Auto Scaling group of $EnvName" }
Invoke-Aws autoscaling update-auto-scaling-group --auto-scaling-group-name $asg `
    --min-size 0 --max-size 0 --desired-capacity 0 --region $Region | Out-Null
Write-Host "Auto Scaling group $asg -> 0 instances"

Write-Host "`n=== 2/3  Terraform: remove the NAT Gateway, disable the schedule ===" -ForegroundColor Cyan
Write-Host "Check the plan: it should DESTROY only the NAT gateway, its EIP and 2 routes, and CHANGE the schedule." -ForegroundColor Yellow
Write-Host "If the demo extras (demo.tfvars) are on, it ALSO removes them: the read replica, ElastiCache, the endpoints and NAT 2, and turns Multi-AZ off. That is expected (resume with .\resume.ps1 -Demo)." -ForegroundColor Yellow
terraform apply "-var-file=terraform.tfvars" "-var=paused=true"
if ($LASTEXITCODE -ne 0) { throw "terraform apply failed (or you answered no)" }

Write-Host "`n=== 3/3  Stopping the database ===" -ForegroundColor Cyan
$status = ("$(Invoke-Aws rds describe-db-instances --db-instance-identifier $DbId --region $Region --query 'DBInstances[0].DBInstanceStatus' --output text)").Trim()
if ($status -eq 'modifying') {
    # Turning Multi-AZ off (after the demo extras) keeps the database busy for a few minutes
    Write-Host "$DbId is still being modified; waiting until it is available..."
    Invoke-Aws rds wait db-instance-available --db-instance-identifier $DbId --region $Region | Out-Null
    $status = 'available'
}
if ($status -eq 'available') {
    Invoke-Aws rds stop-db-instance --db-instance-identifier $DbId --region $Region | Out-Null
    Write-Host "$DbId is stopping (takes a few minutes)."
} else {
    Write-Host "$DbId is '$status', not stopping it."
}

Write-Host "`nPAUSED. Data, URL and settings are kept." -ForegroundColor Green
Write-Host "Remember: AWS starts a stopped RDS database again by itself after 7 days."
Write-Host "Tomorrow run:  .\resume.ps1"
