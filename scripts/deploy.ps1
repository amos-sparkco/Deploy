# TaliOnTheWave Deployment Script (PowerShell)
# This script manages deployment across different environments

param(
    [Parameter(Mandatory=$true, Position=0)]
    [ValidateSet("deploy", "stop", "restart", "logs", "status", "backup", "setup", "help")]
    [string]$Command,
    
    [Parameter(Position=1)]
    [ValidateSet("dev", "development", "staging", "prod", "production")]
    [string]$Environment,
    
    [Parameter(Position=2)]
    [string]$Service,
    
    [string]$CodePath = "C:\programming\sparkco\TaliOnTheWave",
    
    [switch]$Force
)

# Configuration
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$DeploymentRoot = Split-Path -Parent $ScriptDir

# Logging functions
function Write-Log {
    param([string]$Message)
    Write-Host "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" -ForegroundColor Green
}

function Write-Error-Log {
    param([string]$Message)
    Write-Host "[ERROR] $Message" -ForegroundColor Red
}

function Write-Warning-Log {
    param([string]$Message)
    Write-Host "[WARNING] $Message" -ForegroundColor Yellow
}

function Write-Info-Log {
    param([string]$Message)
    Write-Host "[INFO] $Message" -ForegroundColor Blue
}

# Help function
function Show-Help {
    Write-Host @"
TaliOnTheWave Deployment Script (PowerShell)

Usage: .\deploy.ps1 [COMMAND] [ENVIRONMENT] [OPTIONS]

Commands:
    deploy <env>        Deploy to environment (dev|staging|prod)
    stop <env>          Stop services in environment
    restart <env>       Restart services in environment  
    logs <env> [service] View logs for environment
    status <env>        Show status of services
    backup <env>        Backup database for environment
    setup <env>         Initial setup for environment
    
Environments:
    dev, development    Development environment
    staging            Staging environment  
    prod, production   Production environment

Options:
    -CodePath          Path to TaliOnTheWave code repository
    -Force             Force deployment without confirmation

Examples:
    .\deploy.ps1 deploy prod
    .\deploy.ps1 setup dev -CodePath "D:\projects\TaliOnTheWave"
    .\deploy.ps1 logs staging backend
    .\deploy.ps1 backup prod
"@
}

# Validate and normalize environment
function Get-NormalizedEnvironment {
    param([string]$Env)
    
    switch ($Env.ToLower()) {
        { $_ -in @("dev", "development") } { return "development" }
        "staging" { return "staging" }
        { $_ -in @("prod", "production") } { return "production" }
        default {
            Write-Error-Log "Invalid environment: $Env"
            Write-Error-Log "Valid environments: dev, staging, prod"
            exit 1
        }
    }
}

# Check if code repository exists
function Test-CodeRepository {
    param([string]$Path)
    
    if (-not (Test-Path $Path)) {
        Write-Error-Log "Code repository not found at: $Path"
        Write-Error-Log "Please specify the correct path with -CodePath parameter"
        exit 1
    }
    
    if (-not (Test-Path (Join-Path $Path "package.json"))) {
        Write-Error-Log "Invalid TaliOnTheWave repository: package.json not found"
        exit 1
    }
    
    Write-Log "Code repository found at: $Path"
    $env:TALI_CODE_PATH = $Path
}

# Load environment configuration
function Import-Environment {
    param([string]$Env)
    
    $EnvFile = Join-Path $DeploymentRoot "environments\.env.$Env"
    
    if (-not (Test-Path $EnvFile)) {
        Write-Error-Log "Environment file not found: $EnvFile"
        Write-Error-Log "Please copy from template and configure: .env.$Env.template"
        exit 1
    }
    
    Write-Log "Loading environment configuration: $Env"
    
    # Load environment variables from file
    Get-Content $EnvFile | ForEach-Object {
        if ($_ -match '^([^#][^=]+)=(.*)$') {
            [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], "Process")
        }
    }
}

# Deploy function
function Invoke-Deploy {
    param([string]$Env, [bool]$ForceFlag)
    
    Write-Log "Starting deployment to $Env environment..."
    
    # Load environment
    Import-Environment $Env
    
    # Check code repository
    Test-CodeRepository $env:TALI_CODE_PATH
    
    # Confirmation for production
    if ($Env -eq "production" -and -not $ForceFlag) {
        Write-Warning-Log "You are about to deploy to PRODUCTION!"
        $confirm = Read-Host "Are you sure you want to continue? (yes/no)"
        if ($confirm -ne "yes") {
            Write-Info-Log "Deployment cancelled."
            exit 0
        }
    }
    
    # Pull latest code
    Write-Log "Pulling latest code from repository..."
    Push-Location $env:TALI_CODE_PATH
    try {
        git pull origin main
    }
    catch {
        Write-Warning-Log "Could not pull latest code. Continuing with current version."
    }
    finally {
        Pop-Location
    }
    
    # Create backup for production
    if ($Env -eq "production") {
        Write-Log "Creating backup before deployment..."
        Invoke-BackupDatabase $Env
    }
    
    # Deploy with docker-compose
    Write-Log "Deploying services..."
    Set-Location $DeploymentRoot
    
    docker-compose -f "docker-compose.$Env.yml" down --remove-orphans
    docker-compose -f "docker-compose.$Env.yml" build --no-cache
    docker-compose -f "docker-compose.$Env.yml" up -d
    
    # Health check
    Write-Log "Performing health check..."
    Start-Sleep -Seconds 10
    
    $status = docker-compose -f "docker-compose.$Env.yml" ps
    if ($status -match "unhealthy|Exit") {
        Write-Error-Log "Some services are not healthy. Check logs with: .\deploy.ps1 logs $Env"
        exit 1
    }
    
    Write-Log "Deployment to $Env completed successfully!"
}

# Stop services
function Stop-Services {
    param([string]$Env)
    
    Write-Log "Stopping $Env environment services..."
    Set-Location $DeploymentRoot
    docker-compose -f "docker-compose.$Env.yml" down
    Write-Log "$Env environment stopped."
}

# Restart services
function Restart-Services {
    param([string]$Env)
    
    Write-Log "Restarting $Env environment services..."
    Set-Location $DeploymentRoot
    docker-compose -f "docker-compose.$Env.yml" restart
    Write-Log "$Env environment restarted."
}

# View logs
function Show-Logs {
    param([string]$Env, [string]$ServiceName = "")
    
    Set-Location $DeploymentRoot
    
    if ($ServiceName) {
        Write-Log "Showing logs for $ServiceName in $Env environment..."
        docker-compose -f "docker-compose.$Env.yml" logs -f --tail=100 $ServiceName
    }
    else {
        Write-Log "Showing logs for all services in $Env environment..."
        docker-compose -f "docker-compose.$Env.yml" logs -f --tail=100
    }
}

# Show status
function Show-Status {
    param([string]$Env)
    
    Write-Log "Status for $Env environment:"
    Set-Location $DeploymentRoot
    docker-compose -f "docker-compose.$Env.yml" ps
}

# Backup database
function Invoke-BackupDatabase {
    param([string]$Env)
    
    $BackupDir = Join-Path $DeploymentRoot "backups"
    $Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $BackupFile = Join-Path $BackupDir "mongodb_${Env}_${Timestamp}.gz"
    
    if (-not (Test-Path $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }
    
    Write-Log "Creating database backup for $Env environment..."
    
    Set-Location $DeploymentRoot
    
    # Get MongoDB container name
    $MongoContainer = docker-compose -f "docker-compose.$Env.yml" ps -q mongodb
    
    if (-not $MongoContainer) {
        Write-Error-Log "MongoDB container not found for $Env environment"
        exit 1
    }
    
    # Create backup
    docker exec $MongoContainer mongodump --archive --gzip | Out-File -FilePath $BackupFile -Encoding Byte
    
    Write-Log "Backup created: $BackupFile"
}

# Setup environment
function Initialize-Environment {
    param([string]$Env)
    
    Write-Log "Setting up $Env environment..."
    
    # Check code repository
    Test-CodeRepository $CodePath
    
    # Create environment file if it doesn't exist
    $EnvFile = Join-Path $DeploymentRoot "environments\.env.$Env"
    $TemplateFile = Join-Path $DeploymentRoot "environments\.env.$Env.template"
    
    if (-not (Test-Path $EnvFile)) {
        if (Test-Path $TemplateFile) {
            Copy-Item $TemplateFile $EnvFile
            Write-Log "Created environment file: $EnvFile"
            Write-Warning-Log "Please edit $EnvFile with your configuration before deploying"
        }
        else {
            Write-Error-Log "Template file not found: $TemplateFile"
            exit 1
        }
    }
    else {
        Write-Info-Log "Environment file already exists: $EnvFile"
    }
    
    # Update TALI_CODE_PATH in environment file
    $content = Get-Content $EnvFile
    $content = $content -replace "TALI_CODE_PATH=.*", "TALI_CODE_PATH=$CodePath"
    Set-Content -Path $EnvFile -Value $content
    
    Write-Log "Setup completed for $Env environment"
    Write-Info-Log "Next steps:"
    Write-Info-Log "1. Edit $EnvFile with your configuration"
    Write-Info-Log "2. Run: .\deploy.ps1 deploy $Env"
}

# Main execution
try {
    switch ($Command.ToLower()) {
        "help" {
            Show-Help
            exit 0
        }
        "deploy" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for deploy command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Invoke-Deploy $NormalizedEnv $Force
        }
        "stop" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for stop command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Stop-Services $NormalizedEnv
        }
        "restart" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for restart command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Restart-Services $NormalizedEnv
        }
        "logs" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for logs command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Show-Logs $NormalizedEnv $Service
        }
        "status" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for status command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Show-Status $NormalizedEnv
        }
        "backup" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for backup command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Invoke-BackupDatabase $NormalizedEnv
        }
        "setup" {
            if (-not $Environment) {
                Write-Error-Log "Environment required for setup command"
                exit 1
            }
            $NormalizedEnv = Get-NormalizedEnvironment $Environment
            Initialize-Environment $NormalizedEnv
        }
        default {
            Write-Error-Log "Unknown command: $Command"
            Show-Help
            exit 1
        }
    }
}
catch {
    Write-Error-Log "An error occurred: $($_.Exception.Message)"
    exit 1
}