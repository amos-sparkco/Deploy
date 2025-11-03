# TaliOnTheWave Deployment Area

This directory contains all deployment configurations and scripts for the TaliOnTheWave application.

## Directory Structure

```
TaliOnTheWave-deployment/
├── deployment.config.yml          # Main deployment configuration
├── docker-compose.development.yml # Development environment
├── docker-compose.staging.yml     # Staging environment  
├── docker-compose.production.yml  # Production environment
├── backups/                       # Database backups
├── configs/                       # Additional configurations
│   ├── nginx/                     # Nginx configurations
│   └── ssl/                       # SSL certificates
├── environments/                  # Environment-specific configs
│   ├── .env.development.template
│   ├── .env.staging.template
│   └── .env.production.template
├── monitoring/                    # Monitoring configurations
└── scripts/                       # Deployment scripts
    ├── deploy.sh                  # Bash deployment script
    └── deploy.ps1                 # PowerShell deployment script
```

## Prerequisites

1. **Docker & Docker Compose**: Ensure Docker and Docker Compose are installed
2. **Git**: For code repository management
3. **TaliOnTheWave Code**: The main application repository

## Quick Start

### 1. Initial Setup

```powershell
# Setup development environment
.\scripts\deploy.ps1 setup dev

# Setup production environment  
.\scripts\deploy.ps1 setup prod -CodePath "C:\path\to\TaliOnTheWave"
```

### 2. Configure Environment

Edit the environment files created in `environments/` directory:
- `.env.development` - Development settings
- `.env.staging` - Staging settings  
- `.env.production` - Production settings

### 3. Deploy

```powershell
# Deploy to development
.\scripts\deploy.ps1 deploy dev

# Deploy to staging
.\scripts\deploy.ps1 deploy staging

# Deploy to production (with confirmation)
.\scripts\deploy.ps1 deploy prod
```

## Common Commands

```powershell
# View service status
.\scripts\deploy.ps1 status prod

# View logs
.\scripts\deploy.ps1 logs prod
.\scripts\deploy.ps1 logs prod backend  # Specific service

# Stop services
.\scripts\deploy.ps1 stop prod

# Restart services
.\scripts\deploy.ps1 restart prod

# Create backup
.\scripts\deploy.ps1 backup prod
```

## Environment Configuration

### Development
- Uses port 8080 for frontend
- Uses port 3000 for backend
- Uses port 27018 for MongoDB
- Hot reload enabled
- Debug logging

### Staging  
- Uses port 8080 for frontend
- Uses port 3001 for backend
- Uses port 27019 for MongoDB
- Production-like configuration
- Testing database

### Production
- Uses port 80/443 for frontend (with SSL)
- Uses port 3000 for backend  
- Uses port 27017 for MongoDB
- Uses Redis for caching
- Full monitoring and backups

## Security Notes

1. **Never commit .env files** - They contain sensitive information
2. **Use strong passwords** - Especially for production databases
3. **Enable SSL** - Configure SSL certificates for production
4. **Regular backups** - Automated backups are created before production deployments

## Troubleshooting

### Common Issues

1. **Port already in use**:
   ```powershell
   # Stop conflicting services
   .\scripts\deploy.ps1 stop dev
   ```

2. **Database connection issues**:
   ```powershell
   # Check MongoDB logs
   .\scripts\deploy.ps1 logs prod mongodb
   ```

3. **Build failures**:
   ```powershell
   # Check if code path is correct
   # Ensure TALI_CODE_PATH is set correctly in .env file
   ```

### Logs Location

- Application logs: `docker-compose logs`
- Backup files: `./backups/`
- Environment configs: `./environments/`

## Code Repository Integration

The deployment scripts automatically reference the TaliOnTheWave code repository:

- **Code Location**: Configurable via `TALI_CODE_PATH` in environment files
- **Auto-update**: Scripts can pull latest code before deployment
- **Build Context**: Docker builds use the code repository as build context

This separation allows you to:
- Keep deployment configs versioned separately from application code
- Deploy the same code to different environments with different configurations
- Maintain deployment history and rollback capabilities
- Share deployment configurations across teams without exposing application code