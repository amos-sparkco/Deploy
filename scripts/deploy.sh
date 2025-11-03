#!/bin/bash

# TaliOnTheWave Deployment Script
# This script manages deployment across different environments

set -e  # Exit on any error

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOYMENT_ROOT="$(dirname "$SCRIPT_DIR")"
DEFAULT_CODE_PATH="C:/programming/sparkco/TaliOnTheWave"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

error() {
    echo -e "${RED}[ERROR] $1${NC}" >&2
}

warning() {
    echo -e "${YELLOW}[WARNING] $1${NC}"
}

info() {
    echo -e "${BLUE}[INFO] $1${NC}"
}

# Help function
show_help() {
    cat << EOF
TaliOnTheWave Deployment Script

Usage: $0 [COMMAND] [OPTIONS]

Commands:
    deploy <env>        Deploy to environment (dev|staging|prod)
    stop <env>          Stop services in environment
    restart <env>       Restart services in environment  
    logs <env> [service] View logs for environment
    status <env>        Show status of services
    backup <env>        Backup database for environment
    restore <env> <file> Restore database from backup
    update              Pull latest code and redeploy
    setup <env>         Initial setup for environment
    
Environments:
    dev, development    Development environment
    staging            Staging environment  
    prod, production   Production environment

Options:
    -c, --code-path     Path to TaliOnTheWave code repository
    -f, --force         Force deployment without confirmation
    -h, --help          Show this help message

Examples:
    $0 deploy prod
    $0 setup dev --code-path /path/to/TaliOnTheWave
    $0 logs staging backend
    $0 backup prod
EOF
}

# Validate environment
validate_environment() {
    local env=$1
    case $env in
        dev|development)
            echo "development"
            ;;
        staging)
            echo "staging" 
            ;;
        prod|production)
            echo "production"
            ;;
        *)
            error "Invalid environment: $env"
            error "Valid environments: dev, staging, prod"
            exit 1
            ;;
    esac
}

# Check if code repository exists
check_code_repository() {
    local code_path=${1:-$DEFAULT_CODE_PATH}
    
    if [ ! -d "$code_path" ]; then
        error "Code repository not found at: $code_path"
        error "Please specify the correct path with --code-path option"
        exit 1
    fi
    
    if [ ! -f "$code_path/package.json" ]; then
        error "Invalid TaliOnTheWave repository: package.json not found"
        exit 1
    fi
    
    log "Code repository found at: $code_path"
    export TALI_CODE_PATH="$code_path"
}

# Load environment configuration
load_environment() {
    local env=$1
    local env_file="$DEPLOYMENT_ROOT/environments/.env.$env"
    
    if [ ! -f "$env_file" ]; then
        error "Environment file not found: $env_file"
        error "Please copy from template and configure: .env.$env.template"
        exit 1
    fi
    
    log "Loading environment configuration: $env"
    set -o allexport
    source "$env_file"
    set +o allexport
}

# Deploy function
deploy() {
    local env=$1
    local force=${2:-false}
    
    log "Starting deployment to $env environment..."
    
    # Load environment
    load_environment "$env"
    
    # Check code repository
    check_code_repository "$TALI_CODE_PATH"
    
    # Confirmation for production
    if [ "$env" = "production" ] && [ "$force" = "false" ]; then
        warning "You are about to deploy to PRODUCTION!"
        read -p "Are you sure you want to continue? (yes/no): " confirm
        if [ "$confirm" != "yes" ]; then
            info "Deployment cancelled."
            exit 0
        fi
    fi
    
    # Pull latest code
    log "Pulling latest code from repository..."
    cd "$TALI_CODE_PATH"
    git pull origin main || warning "Could not pull latest code. Continuing with current version."
    
    # Return to deployment directory
    cd "$DEPLOYMENT_ROOT"
    
    # Create backup for production
    if [ "$env" = "production" ]; then
        log "Creating backup before deployment..."
        backup_database "$env"
    fi
    
    # Deploy with docker-compose
    log "Deploying services..."
    docker-compose -f "docker-compose.$env.yml" down --remove-orphans
    docker-compose -f "docker-compose.$env.yml" build --no-cache
    docker-compose -f "docker-compose.$env.yml" up -d
    
    # Health check
    log "Performing health check..."
    sleep 10
    if docker-compose -f "docker-compose.$env.yml" ps | grep -q "unhealthy\|Exit"; then
        error "Some services are not healthy. Check logs with: $0 logs $env"
        exit 1
    fi
    
    log "Deployment to $env completed successfully!"
}

# Stop services
stop_services() {
    local env=$1
    log "Stopping $env environment services..."
    docker-compose -f "docker-compose.$env.yml" down
    log "$env environment stopped."
}

# Restart services  
restart_services() {
    local env=$1
    log "Restarting $env environment services..."
    docker-compose -f "docker-compose.$env.yml" restart
    log "$env environment restarted."
}

# View logs
view_logs() {
    local env=$1
    local service=${2:-}
    
    if [ -n "$service" ]; then
        log "Showing logs for $service in $env environment..."
        docker-compose -f "docker-compose.$env.yml" logs -f --tail=100 "$service"
    else
        log "Showing logs for all services in $env environment..."
        docker-compose -f "docker-compose.$env.yml" logs -f --tail=100
    fi
}

# Show status
show_status() {
    local env=$1
    log "Status for $env environment:"
    docker-compose -f "docker-compose.$env.yml" ps
}

# Backup database
backup_database() {
    local env=$1
    local backup_dir="$DEPLOYMENT_ROOT/backups"
    local timestamp=$(date +"%Y%m%d_%H%M%S")
    local backup_file="$backup_dir/mongodb_${env}_${timestamp}.gz"
    
    mkdir -p "$backup_dir"
    
    log "Creating database backup for $env environment..."
    
    # Get MongoDB container name
    local mongo_container=$(docker-compose -f "docker-compose.$env.yml" ps -q mongodb)
    
    if [ -z "$mongo_container" ]; then
        error "MongoDB container not found for $env environment"
        exit 1
    fi
    
    # Create backup
    docker exec "$mongo_container" mongodump --archive --gzip > "$backup_file"
    
    log "Backup created: $backup_file"
}

# Setup environment
setup_environment() {
    local env=$1
    local code_path=${2:-$DEFAULT_CODE_PATH}
    
    log "Setting up $env environment..."
    
    # Check code repository
    check_code_repository "$code_path"
    
    # Create environment file if it doesn't exist
    local env_file="$DEPLOYMENT_ROOT/environments/.env.$env"
    local template_file="$DEPLOYMENT_ROOT/environments/.env.$env.template"
    
    if [ ! -f "$env_file" ]; then
        if [ -f "$template_file" ]; then
            cp "$template_file" "$env_file"
            log "Created environment file: $env_file"
            warning "Please edit $env_file with your configuration before deploying"
        else
            error "Template file not found: $template_file"
            exit 1
        fi
    else
        info "Environment file already exists: $env_file"
    fi
    
    # Update TALI_CODE_PATH in environment file
    sed -i "s|TALI_CODE_PATH=.*|TALI_CODE_PATH=$code_path|" "$env_file"
    
    log "Setup completed for $env environment"
    info "Next steps:"
    info "1. Edit $env_file with your configuration"
    info "2. Run: $0 deploy $env"
}

# Main script logic
main() {
    # Parse command line arguments
    local command=""
    local environment=""
    local code_path=""
    local force=false
    local service=""
    local backup_file=""
    
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_help
                exit 0
                ;;
            -c|--code-path)
                code_path="$2"
                shift 2
                ;;
            -f|--force)
                force=true
                shift
                ;;
            deploy|stop|restart|logs|status|backup|restore|update|setup)
                command="$1"
                shift
                ;;
            *)
                if [ -z "$environment" ]; then
                    environment="$1"
                elif [ -z "$service" ] && [ "$command" = "logs" ]; then
                    service="$1"
                elif [ -z "$backup_file" ] && [ "$command" = "restore" ]; then
                    backup_file="$1"
                else
                    error "Unknown argument: $1"
                    show_help
                    exit 1
                fi
                shift
                ;;
        esac
    done
    
    # Validate command
    if [ -z "$command" ]; then
        error "No command specified"
        show_help
        exit 1
    fi
    
    # Set code path
    if [ -n "$code_path" ]; then
        DEFAULT_CODE_PATH="$code_path"
    fi
    
    # Execute command
    case $command in
        deploy)
            if [ -z "$environment" ]; then
                error "Environment required for deploy command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            deploy "$environment" "$force"
            ;;
        stop)
            if [ -z "$environment" ]; then
                error "Environment required for stop command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            stop_services "$environment"
            ;;
        restart)
            if [ -z "$environment" ]; then
                error "Environment required for restart command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            restart_services "$environment"
            ;;
        logs)
            if [ -z "$environment" ]; then
                error "Environment required for logs command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            view_logs "$environment" "$service"
            ;;
        status)
            if [ -z "$environment" ]; then
                error "Environment required for status command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            show_status "$environment"
            ;;
        backup)
            if [ -z "$environment" ]; then
                error "Environment required for backup command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            backup_database "$environment"
            ;;
        setup)
            if [ -z "$environment" ]; then
                error "Environment required for setup command"
                exit 1
            fi
            environment=$(validate_environment "$environment")
            setup_environment "$environment" "$code_path"
            ;;
        *)
            error "Unknown command: $command"
            show_help
            exit 1
            ;;
    esac
}

# Run main function
main "$@"