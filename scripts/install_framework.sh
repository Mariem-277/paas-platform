#!/bin/bash
set -euo pipefail

FRAMEWORK="${1:?Usage: install_framework.sh <framework>}"
export DEBIAN_FRONTEND=noninteractive
echo "==> Attente du réseau"
for i in $(seq 1 30); do
  if getent hosts archive.ubuntu.com >/dev/null && getent hosts github.com >/dev/null; then
    break
  fi
  sleep 2
done
getent hosts github.com >/dev/null || { echo "Pas d'accès réseau" >&2; exit 1; }
echo "==> Mise à jour des paquets"
apt-get update -y
apt-get install -y nginx git curl ca-certificates sudo

case "$FRAMEWORK" in
  flask|django)
    apt-get install -y python3 python3-venv python3-pip
    ;;
  nodejs)
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
    apt-get install -y nodejs
    ;;
  laravel)
    apt-get install -y php-fpm php-cli php-mbstring php-xml php-curl php-zip php-sqlite3 unzip composer
    ;;
  static)
    echo "Rien de plus à installer"
    ;;
  *)
    echo "Framework inconnu : $FRAMEWORK" >&2
    exit 1
    ;;
esac

systemctl enable --now nginx
echo "==> Installation terminée pour $FRAMEWORK"
