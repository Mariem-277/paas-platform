#!/bin/bash
set -euo pipefail

FRAMEWORK="${1:?framework}"
REPO_URL="${2:?url du depot}"
BRANCH="${3:?branche}"
APP_NAME="${4:?nom de l application}"

[[ "$REPO_URL" =~ ^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || { echo "URL invalide"; exit 1; }
[[ "$BRANCH"   =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "Branche invalide"; exit 1; }
[[ "$APP_NAME" =~ ^[a-z0-9-]+$ ]] || { echo "Nom invalide"; exit 1; }

APP_DIR="/opt/$APP_NAME"
APP_USER="appuser"

id "$APP_USER" &>/dev/null || useradd --system --create-home --shell /usr/sbin/nologin "$APP_USER"

echo "==> Clonage du dépôt"
rm -rf "$APP_DIR"
GIT_TERMINAL_PROMPT=0 git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$APP_DIR"
chown -R "$APP_USER":"$APP_USER" "$APP_DIR"

write_nginx_proxy() {
  cat > /etc/nginx/sites-available/default <<EOF
server {
    listen 80 default_server;
    location / {
        proxy_pass http://127.0.0.1:$1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
    }
}
EOF
  rm -f /etc/nginx/sites-enabled/default
  ln -s /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
  nginx -t
  systemctl restart nginx
}

write_service() {
  cat > "/etc/systemd/system/$APP_NAME.service" <<EOF
[Unit]
Description=$APP_NAME ($FRAMEWORK)
After=network.target

[Service]
User=$APP_USER
WorkingDirectory=$APP_DIR
Environment=PORT=$1
ExecStart=$2
Restart=always

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now "$APP_NAME"
}

case "$FRAMEWORK" in
  flask)
    sudo -u "$APP_USER" python3 -m venv "$APP_DIR/venv"
    sudo -u "$APP_USER" "$APP_DIR/venv/bin/pip" install -r "$APP_DIR/requirements.txt"
    write_service 8000 "$APP_DIR/venv/bin/gunicorn --bind 127.0.0.1:8000 app:app"
    write_nginx_proxy 8000
    ;;
  static)
    rm -rf /var/www/html/*
    cp -r "$APP_DIR"/. /var/www/html/
    rm -rf /var/www/html/.git
    chown -R www-data:www-data /var/www/html
    cat > /etc/nginx/sites-available/default <<EOF
server {
    listen 80 default_server;
    root /var/www/html;
    index index.html;
    location / { try_files \$uri \$uri/ =404; }
}
EOF
    rm -f /etc/nginx/sites-enabled/default
    ln -s /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
    nginx -t
    systemctl restart nginx
    ;;
  nodejs)
    cd "$APP_DIR"
    sudo -u "$APP_USER" npm install --omit=dev
    write_service 3000 "/usr/bin/npm start"
    write_nginx_proxy 3000
    ;;
  *)
    echo "Framework non géré pour l'instant : $FRAMEWORK" >&2
    exit 1
    ;;
esac

echo "==> Application $APP_NAME en ligne"
