#!/bin/bash

# --- НАСТРОЙКИ (МОЖНО МЕНЯТЬ) ---
PROJECT_DIR="web-server"
DB_ROOT_PASS="root"       # Пароль для root пользователя MySQL
DB_NAME="my_app_db"       # Имя базы данных
PMA_PORT="1500"           # Порт для phpMyAdmin
# --------------------------------

# Выход при ошибке
set -e

# Цвета для красоты
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

# Проверка прав root
if [ "$EUID" -ne 0 ]; then
  echo -e "${RED}Пожалуйста, запустите этот скрипт с sudo!${NC}"
  echo "Пример: sudo ./full_install.sh"
  exit 1
fi

# Определение реального пользователя (кто вызвал sudo), чтобы права на папку были корректные
REAL_USER="${SUDO_USER:-$USER}"

echo -e "${BLUE}=== ЭТАП 1: Установка/Проверка Docker ===${NC}"

if command -v docker &> /dev/null; then
    echo -e "${GREEN}Docker уже установлен. Пропускаем установку.${NC}"
else
    echo "Обновление пакетов..."
    apt-get update -qq

    echo "Установка зависимостей..."
    apt-get install -y ca-certificates curl gnupg

    echo "Добавление ключей Docker..."
    install -m 0755 -d /etc/apt/keyrings
    if [ -f /etc/apt/keyrings/docker.gpg ]; then rm /etc/apt/keyrings/docker.gpg; fi
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg

    echo "Добавление репозитория..."
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
      tee /etc/apt/sources.list.d/docker.list > /dev/null

    echo "Установка Docker Engine..."
    apt-get update -qq
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    echo "Запуск сервиса..."
    systemctl enable docker
    systemctl start docker
    
    # Добавляем пользователя в группу docker
    usermod -aG docker "$REAL_USER"
    echo -e "${GREEN}Docker успешно установлен!${NC}"
fi

echo -e "${BLUE}=== ЭТАП 2: Создание конфигурации проекта ===${NC}"

# Переходим в папку пользователя, чтобы не создавать проект в /root, если скрипт запущен оттуда случайно
cd /home/"$REAL_USER" || exit

# Создаем папку проекта
if [ ! -d "$PROJECT_DIR" ]; then
    mkdir -p "$PROJECT_DIR"
    echo "Создана папка: $PROJECT_DIR"
else
    echo "Папка $PROJECT_DIR уже существует, используем её."
fi

cd "$PROJECT_DIR"

# Генерируем docker-compose.yml
echo "Генерация docker-compose.yml..."
cat <<EOF > docker-compose.yml
services:
  db:
    image: mysql:8.0
    container_name: mysql_container
    command: --default-authentication-plugin=mysql_native_password
    restart: always
    environment:
      MYSQL_ROOT_PASSWORD: ${DB_ROOT_PASS}
      MYSQL_DATABASE: ${DB_NAME}
    volumes:
      - db_data:/var/lib/mysql
    networks:
      - dev-net

  phpmyadmin:
    image: phpmyadmin
    container_name: pma_container
    restart: always
    depends_on:
      - db
    ports:
      - "${PMA_PORT}:80"
    environment:
      PMA_HOST: db
      MYSQL_ROOT_PASSWORD: ${DB_ROOT_PASS}
    networks:
      - dev-net

volumes:
  db_data:

networks:
  dev-net:
    driver: bridge
EOF

# Исправляем права на папку (возвращаем владельца от root к пользователю)
chown -R "$REAL_USER":"$REAL_USER" .

echo -e "${BLUE}=== ЭТАП 3: Запуск контейнеров ===${NC}"

docker compose up -d

echo -e "${GREEN}=============================================${NC}"
echo -e "${GREEN}   УСТАНОВКА И ЗАПУСК ЗАВЕРШЕНЫ УСПЕШНО!     ${NC}"
echo -e "${GREEN}=============================================${NC}"
echo -e "📂 Папка проекта: $(pwd)"
echo -e "🌍 phpMyAdmin:    http://localhost:${PMA_PORT} (или IP сервера)"
echo -e "🛢  MySQL Host:    db (внутри сети докера)"
echo -e "🔑 Root Pass:     ${DB_ROOT_PASS}"
echo -e "---------------------------------------------"
echo -e "💡 Совет: Чтобы управлять контейнерами без sudo в будущем,"
echo -e "   выполните: newgrp docker (или перезагрузите сессию)."
