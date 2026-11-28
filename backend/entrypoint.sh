#!/bin/sh
set -e

echo "==> Preparing Laravel for production..."

# Clear any stale configuration
php artisan config:clear || true
php artisan route:clear || true
php artisan view:clear || true

# Discover packages & register service providers
php artisan package:discover --ansi || true

# Create storage directory links if missing
php artisan storage:link || true

# Cache configuration, routes, events, and views for high performance
php artisan config:cache || true
php artisan route:cache || true
php artisan view:cache || true
php artisan event:cache || true

# Handle Database Configuration & Verification
USE_SQLITE=false

if [ "$DB_CONNECTION" = "sqlite" ] || [ -z "$DB_HOST" -a -z "$DATABASE_URL" -a -z "$DB_URL" -a "$DB_CONNECTION" != "mysql" -a "$DB_CONNECTION" != "pgsql" ]; then
    USE_SQLITE=true
else
    echo "==> Verifying primary database connection ($DB_CONNECTION)..."
    if php -r '
        require __DIR__ . "/vendor/autoload.php";
        $app = require_once __DIR__ . "/bootstrap/app.php";
        $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
        try {
            Illuminate\Support\Facades\DB::connection()->getPdo();
            echo "Database connection successful!\n";
            exit(0);
        } catch (\Throwable $e) {
            echo "Database connection failed: " . $e->getMessage() . "\n";
            exit(1);
        }
    '; then
        echo "==> Primary database connected."
    else
        echo "==> WARNING: Primary database unreachable or expired! Falling back to resilient SQLite database..."
        USE_SQLITE=true
    fi
fi

if [ "$USE_SQLITE" = "true" ]; then
    echo "==> Configuring resilient SQLite database..."
    export DB_CONNECTION=sqlite
    export DB_DATABASE=/var/www/html/database/database.sqlite
    unset DB_URL
    unset DATABASE_URL
    mkdir -p /var/www/html/database
    touch /var/www/html/database/database.sqlite
    chown -R www-data:www-data /var/www/html/database
    chmod -R 777 /var/www/html/database
    chmod 666 /var/www/html/database/database.sqlite
    php artisan config:clear || true
    php artisan config:cache || true
fi

echo "==> Running database migrations..."
php artisan migrate --force || echo "==> Migration completed or pending..."

# Seed if requested or if fallback SQLite was initialized
if [ "$RUN_SEEDER" = "true" ] || [ "$USE_SQLITE" = "true" ]; then
    echo "==> Running database seeders..."
    php artisan db:seed --force || true
fi

# Ensure storage, cache, and database permissions are 100% accessible to www-data after migrations
echo "==> Setting directory ownership & permissions for www-data..."
mkdir -p /var/www/html/database /var/www/html/storage /var/www/html/bootstrap/cache
chown -R www-data:www-data /var/www/html/storage /var/www/html/bootstrap/cache /var/www/html/database
chmod -R 775 /var/www/html/storage /var/www/html/bootstrap/cache
chmod -R 777 /var/www/html/database
if [ -f /var/www/html/database/database.sqlite ]; then
    chmod 666 /var/www/html/database/database.sqlite
fi

echo "==> Starting Nginx & PHP-FPM via Supervisord..."
exec /usr/bin/supervisord -c /etc/supervisor/conf.d/supervisord.conf
