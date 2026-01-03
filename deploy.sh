#!/bin/bash
# deploy.sh - Deploy Assefa Digital Bingo Game

echo "🚀 Assefa Digital Bingo Game - Deployment Script"
echo "=============================================="

# Check if Deno is installed
if ! command -v deno &> /dev/null; then
    echo "❌ Deno is not installed. Installing Deno..."
    curl -fsSL https://deno.land/x/install/install.sh | sh
    export DENO_INSTALL="$HOME/.deno"
    export PATH="$DENO_INSTALL/bin:$PATH"
fi

echo "✅ Deno is installed: $(deno --version)"

# Create project directory structure
echo "📁 Creating project structure..."
mkdir -p logs
mkdir -p backups

# Create required files if they don't exist
if [ ! -f "bingo.html" ]; then
    echo "📄 Creating bingo.html file..."
    echo "Please copy the frontend HTML code to bingo.html"
    exit 1
fi

if [ ! -f "server.ts" ]; then
    echo "📄 Creating server.ts file..."
    echo "Please copy the backend TypeScript code to server.ts"
    exit 1
fi

# Create environment file
echo "🔧 Creating environment configuration..."
cat > .env << EOF
# Assefa Digital Bingo Game Configuration
PORT=8000
HOST=0.0.0.0
MAX_PLAYERS=1000
MAX_ROOMS=100
LOG_LEVEL=info
EOF

# Create systemd service file
echo "📦 Creating systemd service..."
sudo cat > /etc/systemd/system/assefa-bingo.service << EOF
[Unit]
Description=Assefa Digital Bingo Game Server
After=network.target

[Service]
Type=simple
User=$USER
WorkingDirectory=$(pwd)
Environment="PATH=/usr/local/bin:/usr/bin:/bin"
ExecStart=$(which deno) run --allow-net --allow-read --allow-write server.ts
Restart=always
RestartSec=10
StandardOutput=append:logs/assefa-bingo.log
StandardError=append:logs/assefa-bingo-error.log

[Install]
WantedBy=multi-user.target
EOF

# Create startup script
echo "🎯 Creating startup script..."
cat > start.sh << EOF
#!/bin/bash
echo "Starting Assefa Digital Bingo Game..."
echo "Server will run on: http://localhost:8000"
echo "WebSocket endpoint: ws://localhost:8000/ws"
echo ""

# Check if already running
if pgrep -f "deno.*server.ts" > /dev/null; then
    echo "⚠️  Server is already running!"
    echo "To restart, run: ./restart.sh"
    exit 1
fi

# Run server
deno run --allow-net --allow-read --allow-write server.ts
EOF

chmod +x start.sh

# Create restart script
cat > restart.sh << EOF
#!/bin/bash
echo "Restarting Assefa Digital Bingo Game..."

if pgrep -f "deno.*server.ts" > /dev/null; then
    pkill -f "deno.*server.ts"
    sleep 2
fi

./start.sh
EOF

chmod +x restart.sh

# Create stop script
cat > stop.sh << EOF
#!/bin/bash
echo "Stopping Assefa Digital Bingo Game..."

if pgrep -f "deno.*server.ts" > /dev/null; then
    pkill -f "deno.*server.ts"
    echo "✅ Server stopped"
else
    echo "⚠️  Server is not running"
fi
EOF

chmod +x stop.sh

# Create backup script
cat > backup.sh << EOF
#!/bin/bash
echo "Creating backup..."
BACKUP_DIR="backups/\$(date +%Y%m%d_%H%M%S)"
mkdir -p "\$BACKUP_DIR"
cp -r ./* "\$BACKUP_DIR/" 2>/dev/null
echo "✅ Backup created: \$BACKUP_DIR"
EOF

chmod +x backup.sh

# Create SSL setup script (for HTTPS/WSS)
cat > setup-ssl.sh << EOF
#!/bin/bash
echo "🔐 Setting up SSL certificates..."

# Check if mkcert is installed
if ! command -v mkcert &> /dev/null; then
    echo "Installing mkcert..."
    if command -v apt-get &> /dev/null; then
        sudo apt-get update
        sudo apt-get install libnss3-tools
        curl -JLO "https://dl.filippo.io/mkcert/latest?for=linux/amd64"
        chmod +x mkcert-v*-linux-amd64
        sudo mv mkcert-v*-linux-amd64 /usr/local/bin/mkcert
    elif command -v yum &> /dev/null; then
        sudo yum install nss-tools
        curl -JLO "https://dl.filippo.io/mkcert/latest?for=linux/amd64"
        chmod +x mkcert-v*-linux-amd64
        sudo mv mkcert-v*-linux-amd64 /usr/local/bin/mkcert
    fi
fi

# Create certificates
echo "Creating local SSL certificates..."
mkcert -install
mkcert localhost 127.0.0.1 ::1

# Create SSL server script
cat > server-ssl.ts << 'TSEOF'
import { serveTls } from "https://deno.land/std@0.168.0/http/server.ts";
import { handler } from "./server.ts";

const port = 8443;
const certFile = "./localhost+2.pem";
const keyFile = "./localhost+2-key.pem";

console.log(\`🔐 SSL Server running on https://localhost:\${port}\`);
serveTls(handler, { port, certFile, keyFile });
TSEOF

echo "✅ SSL setup complete!"
echo "Run SSL server: deno run --allow-net --allow-read server-ssl.ts"
echo "Access at: https://localhost:8443"
EOF

chmod +x setup-ssl.sh

# Create monitoring script
cat > monitor.sh << EOF
#!/bin/bash
echo "📊 Assefa Bingo Game Monitor"
echo "============================"
echo ""

# Check server status
if pgrep -f "deno.*server.ts" > /dev/null; then
    echo "✅ Server Status: RUNNING"
    echo "PID: \$(pgrep -f 'deno.*server.ts')"
    echo "Uptime: \$(ps -p \$(pgrep -f 'deno.*server.ts') -o etime=)"
else
    echo "❌ Server Status: STOPPED"
fi

echo ""

# Show player count
echo "👥 Player Statistics:"
if [ -f "logs/assefa-bingo.log" ]; then
    echo "Total connections today: \$(grep 'Player.*connected' logs/assefa-bingo.log | wc -l)"
    echo "Current active rooms: \$(grep -c 'room_created' logs/assefa-bingo.log)"
fi

echo ""

# System resources
echo "💻 System Resources:"
echo "CPU Usage: \$(top -bn1 | grep "Cpu(s)" | awk '{print \$2}')%"
echo "Memory Usage: \$(free -h | awk '/^Mem:/ {print \$3 "/" \$2}')"
echo "Disk Usage: \$(df -h . | awk 'NR==2 {print \$3 "/" \$2 " (" \$5 ")"}')"

echo ""

# Recent logs
echo "📝 Recent Logs:"
tail -10 logs/assefa-bingo.log 2>/dev/null || echo "No log file found"
EOF

chmod +x monitor.sh

# Create update script
cat > update.sh << EOF
#!/bin/bash
echo "🔄 Updating Assefa Digital Bingo Game..."

# Backup current version
./backup.sh

# Stop server if running
if pgrep -f "deno.*server.ts" > /dev/null; then
    echo "Stopping current server..."
    ./stop.sh
    sleep 2
fi

# Update Deno dependencies
echo "Updating Deno dependencies..."
deno cache --reload server.ts

# Restart server
echo "Starting updated server..."
./start.sh
EOF

chmod +x update.sh

# Create production deployment script
cat > deploy-production.sh << EOF
#!/bin/bash
echo "🚀 Production Deployment"
echo "======================="

# Set production environment
export NODE_ENV=production
export PORT=443
export HOST=0.0.0.0

# Install PM2 for process management
if ! command -v pm2 &> /dev/null; then
    echo "Installing PM2..."
    npm install -g pm2
fi

# Setup SSL (if needed)
if [ ! -f "privkey.pem" ] || [ ! -f "fullchain.pem" ]; then
    echo "⚠️  SSL certificates not found!"
    echo "Please place your SSL certificates as:"
    echo "  - privkey.pem (private key)"
    echo "  - fullchain.pem (certificate chain)"
    echo ""
    echo "You can get free certificates from Let's Encrypt:"
    echo "  sudo apt-get install certbot"
    echo "  sudo certbot certonly --standalone -d yourdomain.com"
    exit 1
fi

# Create production server
cat > server-production.ts << 'TSEOF'
import { serveTls } from "https://deno.land/std@0.168.0/http/server.ts";
import { handler } from "./server.ts";

const port = 443;
const certFile = "./fullchain.pem";
const keyFile = "./privkey.pem";

console.log(\`🚀 Production Server running on https://0.0.0.0:\${port}\`);
serveTls(handler, { port, certFile, keyFile });
TSEOF

# Start with PM2
echo "Starting production server with PM2..."
pm2 start --name "assefa-bingo" deno -- run --allow-net --allow-read --allow-write server-production.ts

# Save PM2 configuration
pm2 save
pm2 startup

echo ""
echo "✅ Production deployment complete!"
echo "🔗 Access your game at: https://yourdomain.com"
echo "📊 Monitor: pm2 monit"
echo "📝 Logs: pm2 logs assefa-bingo"
EOF

chmod +x deploy-production.sh

# Create NGINX configuration for reverse proxy
cat > nginx-config.conf << EOF
# NGINX Configuration for Assefa Bingo Game
server {
    listen 80;
    server_name yourdomain.com www.yourdomain.com;
    
    # Redirect HTTP to HTTPS
    return 301 https://\$server_name\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name yourdomain.com www.yourdomain.com;
    
    # SSL certificates
    ssl_certificate /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;
    
    # SSL optimization
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    
    # WebSocket support
    location /ws {
        proxy_pass http://localhost:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 86400;
    }
    
    # Static files and main application
    location / {
        proxy_pass http://localhost:8000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        
        # Cache static assets
        location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg)$ {
            expires 1y;
            add_header Cache-Control "public, immutable";
            proxy_pass http://localhost:8000;
        }
    }
    
    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    
    # Gzip compression
    gzip on;
    gzip_vary on;
    gzip_min_length 1024;
    gzip_types text/plain text/css text/xml text/javascript application/javascript application/xml+rss application/json;
}
EOF

# Create README file
cat > README.md << EOF
# 🎮 Assefa Digital Bingo Game

## 📋 Description
A multiplayer digital bingo game system with real-time WebSocket communication, built with Deno and modern web technologies.

## 🚀 Quick Start

### 1. Installation
\`\`\`bash
# Make deployment script executable
chmod +x deploy.sh

# Run deployment script
./deploy.sh
\`\`\`

### 2. Start the Server
\`\`\`bash
./start.sh
\`\`\`

### 3. Access the Game
- Open browser: http://localhost:8000
- WebSocket endpoint: ws://localhost:8000/ws

## 📁 Project Structure
\`\`\`
.
├── bingo.html          # Frontend HTML file
├── server.ts          # Backend Deno server
├── start.sh           # Start server
├── stop.sh            # Stop server
├── restart.sh         # Restart server
├── monitor.sh         # Monitor server status
├── backup.sh          # Backup script
├── update.sh          # Update script
├── setup-ssl.sh       # SSL setup
├── deploy.sh          # Deployment script
├── logs/              # Log files
└── backups/           # Backup directory
\`\`\`

## 🛠️ Management Commands

### Start Server
\`\`\`bash
./start.sh
\`\`\`

### Stop Server
\`\`\`bash
./stop.sh
\`\`\`

### Restart Server
\`\`\`bash
./restart.sh
\`\`\`

### Monitor Status
\`\`\`bash
./monitor.sh
\`\`\`

### Backup Data
\`\`\`bash
./backup.sh
\`\`\`

### Update System
\`\`\`bash
./update.sh
\`\`\`

## 🔧 Configuration

### Environment Variables
Create \`.env\` file:
\`\`\`env
PORT=8000
HOST=0.0.0.0
MAX_PLAYERS=1000
MAX_ROOMS=100
LOG_LEVEL=info
\`\`\`

### SSL/TLS Setup
For HTTPS/WSS:
\`\`\`bash
./setup-ssl.sh
\`\`\`

## 🌐 Production Deployment

### Method 1: Direct with Deno
\`\`\`bash
deno run --allow-net --allow-read --allow-write server.ts
\`\`\`

### Method 2: With PM2 (Recommended)
\`\`\`bash
./deploy-production.sh
\`\`\`

### Method 3: With Docker
\`\`\`bash
# Build Docker image
docker build -t assefa-bingo .

# Run container
docker run -d -p 8000:8000 --name bingo-game assefa-bingo
\`\`\`

## 📊 Features

### Game Types
1. **75-Ball Bingo** - Traditional 5x5 grid
2. **90-Ball Bingo** - British style 9x3 grid
3. **30-Ball Bingo** - Fast-paced 3x3 grid
4. **50-Ball Bingo** - Medium 5x5 grid
5. **Pattern Bingo** - Special patterns to complete
6. **Coverall Bingo** - Mark all numbers

### Multiplayer Features
- Real-time WebSocket communication
- Room-based gameplay
- Player chat system
- Host controls
- Winner announcements
- Player status tracking

### Payment System
- Multiple stake options (25-5000 Birr)
- 3% service charge
- Withdrawal system
- Balance tracking

## 🔒 Security Features
- WebSocket authentication
- Room access control
- Input validation
- Rate limiting
- Secure payment handling

## 📈 Scaling
- Support for 1000+ concurrent players
- 100+ active rooms
- Efficient memory management
- Automatic cleanup

## 🐛 Troubleshooting

### Common Issues

1. **Port already in use**
   \`\`\`bash
   sudo lsof -i :8000
   sudo kill -9 <PID>
   \`\`\`

2. **Deno permission errors**
   \`\`\`bash
   deno run --allow-net --allow-read --allow-write server.ts
   \`\`\`

3. **WebSocket connection issues**
   - Check firewall settings
   - Verify port is open
   - Check browser WebSocket support

### Logs
- Application logs: \`logs/assefa-bingo.log\`
- Error logs: \`logs/assefa-bingo-error.log\`
- Monitor logs: \`tail -f logs/assefa-bingo.log\`

## 🤝 Contributing
1. Fork the repository
2. Create feature branch
3. Commit changes
4. Push to branch
5. Create Pull Request

## 📄 License
This project is licensed under the MIT License.

## 👨‍💻 Developer
**Assefa Gashaye Birhanie**
- Email: assefa.gashaye@example.com
- Phone: +251 918 203 416

## 🙏 Acknowledgments
- Ethiopian Bingo Community
- Deno Development Team
- All Beta Testers

---
*Last Updated: $(date)*
EOF

# Make all scripts executable
chmod +x *.sh

echo ""
echo "✅ Deployment setup complete!"
echo ""
echo "📋 Available commands:"
echo "  ./start.sh          - Start the server"
echo "  ./stop.sh           - Stop the server"
echo "  ./restart.sh        - Restart the server"
echo "  ./monitor.sh        - Monitor server status"
echo "  ./backup.sh         - Create backup"
echo "  ./update.sh         - Update system"
echo "  ./setup-ssl.sh      - Setup SSL certificates"
echo "  ./deploy-production.sh - Production deployment"
echo ""
echo "🚀 To start the server:"
echo "  ./start.sh"
echo ""
echo "🌐 Access the game at: http://localhost:8000"
echo ""
echo "📚 For more information, see README.md"