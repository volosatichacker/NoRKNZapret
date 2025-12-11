#!/bin/bash

# --- НАСТРОЙКИ ---
DOMAIN_NAME="db.norkn.ru"
PMA_PORT="1500"  # <-- Указан ваш порт 1500
# -----------------

# Остановка при ошибке
set -e
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

# Проверка прав root
if [ "$EUID" -ne 0 ]; then
  echo -e "${RED}Запустите скрипт с sudo!${NC}"
  exit 1
fi

echo -e "${BLUE}=== ЭТАП 1: Проверка данных ===${NC}"
echo "Домен: $DOMAIN_NAME"
echo "Целевой порт PMA: $PMA_PORT"
echo ""
read -p "Введите ваш Email (для Certbot): " USER_EMAIL

if [ -z "$USER_EMAIL" ]; then
    echo -e "${RED}Ошибка: Email обязателен.${NC}"
    exit 1
fi

echo -e "${BLUE}=== ЭТАП 2: Установка Nginx и Certbot ===${NC}"
apt-get update -qq
apt-get install -y nginx certbot python3-certbot-nginx

# Проверяем, свободен ли 80 порт для Nginx
if lsof -Pi :80 -sTCP:LISTEN -t >/dev/null ; then
    if ! systemctl is-active --quiet nginx; then
         echo -e "${RED}ВНИМАНИЕ: Порт 80 занят!${NC}"
         echo "Nginx не может запуститься, так как порт 80 занят другим процессом."
         echo "Убедитесь, что ваш Docker контейнер НЕ занимает порт 80."
         exit 1
    fi
fi

systemctl enable nginx
systemctl start nginx

echo -e "${BLUE}=== ЭТАП 3: Создание конфига Nginx ===${NC}"

CONFIG_FILE="/etc/nginx/sites-available/$DOMAIN_NAME"

cat <<EOF > "$CONFIG_FILE"
server {
    listen 80;
    server_name $DOMAIN_NAME;

    location / {
        # Перенаправление на порт 1500
        proxy_pass http://127.0.0.1:${PMA_PORT};
        
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        
        # Настройки для больших дампов БД
        client_max_body_size 512M;
        proxy_connect_timeout 600;
        proxy_send_timeout 600;
        proxy_read_timeout 600;
        send_timeout 600;
    }
}
EOF

# Включаем сайт
ln -sf "$CONFIG_FILE" "/etc/nginx/sites-enabled/"

# Удаляем дефолтный конфиг, чтобы не мешал
rm -f /etc/nginx/sites-enabled/default

# Проверка и перезагрузка
nginx -t
systemctl reload nginx

echo -e "${BLUE}=== ЭТАП 4: Получение SSL (Let's Encrypt) ===${NC}"

certbot --nginx \
    --non-interactive \
    --agree-tos \
    --redirect \
    --email "$USER_EMAIL" \
    -d "$DOMAIN_NAME"

echo -e "${GREEN}===============================================${NC}"
echo -e "${GREEN} ГОТОВО! ${NC}"
echo -e "${GREEN}===============================================${NC}"
echo -e "Адрес: https://$DOMAIN_NAME"
echo -e "Проксируется на: localhost:$PMA_PORT"
