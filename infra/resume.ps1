# Resume the CST Library stack after .\pause.ps1  (about 10-15 minutes)
#
#   cd infra
#   .\resume.ps1          normal setup
#   .\resume.ps1 -Demo    with the demo extras (Multi-AZ, read replica, ElastiCache, endpoints, NAT 2)
#
# What it does:
#   1. Starts the RDS database and waits until it is available
#   2. Terraform: recreates the NAT Gateway, enables the 8 AM schedule
#   3. Scales the Elastic Beanstalk servers back to 2 (max 4)
#   4. Waits until https://<cloudfront>/api/health says ok

param([switch]$Demo)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$Region = 'ap-south-1'
$EnvName = 'cst-library-prod'
$DbId = 'library-db'
$Min = 2
$Max = 4

function Invoke-Aws {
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

Write-Host "`n=== 1/4  Starting the database ===" -ForegroundColor Cyan
$status = ("$(Invoke-Aws rds describe-db-instances --db-instance-identifier $DbId --region $Region --query 'DBInstances[0].DBInstanceStatus' --output text)").Trim()
if ($status -eq 'stopping') {
    Write-Host "$DbId is still stopping; waiting for it to finish first..."
    do { Start-Sleep 30; $status = ("$(Invoke-Aws rds describe-db-instances --db-instance-identifier $DbId --region $Region --query 'DBInstances[0].DBInstanceStatus' --output text)").Trim() } while ($status -eq 'stopping')
}
if ($status -eq 'stopped') {
    Invoke-Aws rds start-db-instance --db-instance-identifier $DbId --region $Region | Out-Null
    Write-Host "$DbId is starting..."
}
Write-Host "Waiting for $DbId to be available (usually 3-8 minutes)..."
Invoke-Aws rds wait db-instance-available --db-instance-identifier $DbId --region $Region | Out-Null
Write-Host "$DbId is available."

Write-Host "`n=== 2/4  Terraform: recreate the NAT Gateway, enable the schedule ===" -ForegroundColor Cyan
Write-Host "Check the plan: it should ADD the NAT gateway, its EIP and 2 routes, and CHANGE the schedule. 0 to destroy." -ForegroundColor Yellow
if ($Demo) {
    Write-Host "-Demo: it also ADDS the demo extras (read replica, ElastiCache, endpoints, NAT 2) and turns Multi-AZ on. This step can take 30-40 minutes." -ForegroundColor Yellow
    terraform apply "-var-file=terraform.tfvars" "-var-file=demo.tfvars"
} else {
    terraform apply "-var-file=terraform.tfvars"
}
if ($LASTEXITCODE -ne 0) { throw "terraform apply failed (or you answered no)" }

Write-Host "`n=== 3/4  Scaling the app servers back to $Min ===" -ForegroundColor Cyan
$asg = ("$(Invoke-Aws elasticbeanstalk describe-environment-resources --environment-name $EnvName --region $Region --query 'EnvironmentResources.AutoScalingGroups[0].Name' --output text)").Trim()
Invoke-Aws autoscaling update-auto-scaling-group --auto-scaling-group-name $asg `
    --min-size $Min --max-size $Max --desired-capacity $Min --region $Region | Out-Null
Write-Host "Auto Scaling group $asg -> $Min instances (max $Max)"

Write-Host "`n=== 4/4  Waiting for the website (usually 5-8 minutes) ===" -ForegroundColor Cyan
$url = (terraform output -raw app_url) + '/api/health'
$deadline = (Get-Date).AddMinutes(20)
while ($true) {
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 10
        if ($r.Content -match '"status":"ok"') { Write-Host "`n$($r.Content)"; break }
    } catch { }
    if ((Get-Date) -gt $deadline) { throw "The site is not healthy after 20 minutes. Check Elastic Beanstalk -> Events." }
    Write-Host -NoNewline "."
    Start-Sleep 20
}

Write-Host "`nRUNNING again: $(terraform output -raw app_url)" -ForegroundColor Green
