#!/bin/bash
# =====================================================================
# TaskManage — EC2 User Data (Ubuntu 24.04, di balik AWS ALB)
# =====================================================================
# Disarankan: panel ini hanya berjalan SEKALI di instance pertama.
# Setelah selesai, buat AMI lalu pakai AMI untuk instance kedua.
#
# Prasyarat (tempel sebelum menjalankan):
#   - Tambahkan parameter SSM Parameter Store (SecureString):
#       /taskmanage/production/env  berisi isi .env produksi lengkap
#   - Beri instance IAM role dengan policy:
#       AmazonSSMManagedInstanceCore + ssm:GetParameter + kms:Decrypt
#
# Ganti nilai di bawah dengan milikmu:
# =====================================================================
set -euo pipefail

# cloud-init menjalankan skrip ini tanpa HOME, sehingga Composer dan npm
# menolak berjalan ("The HOME or COMPOSER_HOME environment variable must be set").
export HOME=/root
export COMPOSER_HOME=/root/.composer
export COMPOSER_ALLOW_SUPERUSER=1

REPO_URL="https://github.com/hillelfaiz/TaskManage---Cloud-Computing.git"
BRANCH="main"
APP_DIR="/var/www/taskmanage"
SSM_ENV_PARAM="/taskmanage/production/env"
AWS_REGION="ap-southeast-2"

export DEBIAN_FRONTEND=noninteractive

# --- 0. Swap 2 GiB ---------------------------------------------------
# t3.micro hanya punya 1 GiB RAM. `npm run build` (Vite 8 + Tailwind 4)
# butuh lebih dari itu dan bisa OOM-killed tanpa swap.
# Swap hanya optimisasi: kalau gagal, deployment tetap dilanjutkan.
if [ ! -f /swapfile ]; then
    if ( fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048 ) \
        && chmod 600 /swapfile \
        && mkswap /swapfile >/dev/null \
        && swapon /swapfile; then
        # grep guard: cegah baris fstab duplikat saat skrip dijalankan ulang
        grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    else
        echo "PERINGATAN: swap gagal dibuat, lanjut tanpa swap"
        rm -f /swapfile
    fi
fi

# --- 1. Paket dasar -------------------------------------------------
# Catatan: paket `awscli` TIDAK tersedia di Ubuntu 24.04 (noble) --
# hanya ada di 22.04 dan sebelumnya. AWS CLI v2 dipasang terpisah di bawah.
apt-get update -y
apt-get install -y --no-install-recommends \
    nginx php8.3-fpm php8.3-cli php8.3-mysql php8.3-mbstring php8.3-xml \
    php8.3-curl php8.3-zip php8.3-bcmath php8.3-gd php8.3-intl \
    git unzip curl ca-certificates supervisor jq

# --- 1b. AWS CLI v2 (installer resmi, bukan paket apt) ---
# `-o` wajib: pada eksekusi ulang /tmp/aws sudah ada dan unzip tanpa -o
# akan menunggu konfirmasi lalu keluar dengan status 1 (skrip berhenti).
if ! command -v aws >/dev/null 2>&1; then
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
    unzip -oq /tmp/awscliv2.zip -d /tmp
    /tmp/aws/install
fi
aws --version

# --- 2. Composer ---
if ! command -v composer >/dev/null 2>&1; then
    curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
fi
composer --version

# --- 3. Node.js 22 LTS ---
# Vite 8 membutuhkan Node >= 20.19 atau >= 22.12
if ! command -v node >/dev/null 2>&1; then
    curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
    apt-get install -y nodejs
fi
node --version

# --- 4. Ambil sumber aplikasi ---
mkdir -p /var/www
if [ ! -d "$APP_DIR/.git" ]; then
    git clone --branch "$BRANCH" --depth 1 "$REPO_URL" "$APP_DIR"
else
    cd "$APP_DIR" && git fetch --depth 1 origin "$BRANCH" && git reset --hard "origin/$BRANCH"
fi
cd "$APP_DIR"

# --- 5. Dependensi PHP (tanpa dev) ---
composer install --no-dev --no-interaction --prefer-dist --optimize-autoloader

# --- 6. Build aset frontend ---
npm ci
npm run build

# --- 7. .env dari SSM Parameter Store ---
aws ssm get-parameter \
    --name "$SSM_ENV_PARAM" \
    --with-decryption \
    --region "$AWS_REGION" \
    --query "Parameter.Value" \
    --output text > "$APP_DIR/.env"

# --- 8. Permission ---
chown -R www-data:www-data "$APP_DIR"
find "$APP_DIR/storage" "$APP_DIR/bootstrap/cache" -type d -exec chmod 775 {} \;
find "$APP_DIR/storage" "$APP_DIR/bootstrap/cache" -type f -exec chmod 664 {} \;

# --- 9. Nginx + PHP-FPM ---
# Catatan: file nginx.conf diambil dari repo (deploy/aws/nginx.conf).
# Untuk instance hasil AMI cukup pakai folder ini apa adanya.
if [ -d "$APP_DIR/deploy/aws" ]; then
    cp "$APP_DIR/deploy/aws/nginx.conf" /etc/nginx/sites-available/taskmanage
    ln -sf /etc/nginx/sites-available/taskmanage /etc/nginx/sites-enabled/taskmanage
    rm -f /etc/nginx/sites-enabled/default
fi
php-fpm8.3 -t
nginx -t
systemctl restart php8.3-fpm
systemctl restart nginx

# --- 10. Supervisor queue worker ---
if [ -f "$APP_DIR/deploy/aws/supervisor-taskmanage.conf" ]; then
    cp "$APP_DIR/deploy/aws/supervisor-taskmanage.conf" /etc/supervisor/conf.d/taskmanage-worker.conf
    supervisorctl reread
    supervisorctl update
fi

# --- 11. Optimasi cache Laravel (TANPA migrate --force) ---
# Migrasi dijalankan sekali secara manual dari instance ini
# (lihat deploy/aws/README.md): php artisan migrate --force
# HOME diarahkan ke APP_DIR supaya Laravel bisa menulis cache sebagai www-data.
sudo -u www-data env HOME="$APP_DIR" php artisan config:cache
sudo -u www-data env HOME="$APP_DIR" php artisan route:cache
sudo -u www-data env HOME="$APP_DIR" php artisan view:cache
sudo -u www-data env HOME="$APP_DIR" php artisan optimize

echo "TaskManage deployment selesai: $APP_DIR"
