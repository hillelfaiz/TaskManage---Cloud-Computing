# TaskManage — Coursework Task Management

Aplikasi web untuk mahasiswa mengelola mata kuliah, tugas, jadwal, catatan, dan tag
dalam satu dashboard. Versi tugas besar **Cloud Computing**: di-deploy di AWS dengan
arsitektur **Web Server (2× EC2) → Load Balancer (ALB) → Database (RDS MySQL)**.

## Fitur

- **Courses**: buat mata kuliah dengan semester, jadwal, dan dosen.
- **Tasks**: tambah, edit, hapus, selesaikan tugas; lampirkan berkas.
- **Tags**: kelola tugas dengan tag kustom.
- **Notes**: tulis catatan + format otomatis via AI (Groq).
- **Semesters**: tetapkan semester aktif & filter dashboard.
- **Dashboard**: tugas mendatang, mata kuliah, dan jadwal.
- **Auth**: register, login, verifikasi email, reset password, profil.

## Teknologi

- **Backend**: PHP 8.3, Laravel 13, Inertia.js
- **Frontend**: Vue 3, Tailwind CSS 4, Vite
- **Database**: MySQL 8 (Amazon RDS pada deployment)
- **Cloud**: AWS EC2 (Nginx + PHP-FPM), Application Load Balancer, RDS MySQL

## Development lokal

```bash
composer install
cp .env.example .env
php artisan key:generate
# atur DB_* di .env (MySQL lokal)
php artisan migrate
npm install
npm run dev
php artisan serve
```

Jalankan test:

```bash
php artisan test
```

## Deployment ke AWS

Lihat panduan lengkap: **[`deploy/aws/README.md`](deploy/aws/README.md)**

Ringkasan arsitektur:

```
Internet → Application Load Balancer (public, 2 AZ)
             ├── EC2 web-1 (Nginx + PHP 8.3-FPM, private subnet)
             └── EC2 web-2 (Nginx + PHP 8.3-FPM, private subnet)
                          ↓
                 Amazon RDS MySQL 8 (private subnet)
```

File pendukung ada di `deploy/aws/`:

| File | Kegunaan |
|---|---|
| `user-data.sh` | Skrip bootstrap EC2 (install Nginx/PHP/Node, clone app, build, set env dari SSM) |
| `nginx.conf` | Virtual host Nginx + header `X-Served-By` untuk bukti load balancing |
| `supervisor-taskmanage.conf` | Worker queue Laravel |
| `.env.production.example` | Template `.env` produksi AWS |

## Struktur project

```
app/
  Http/Controllers/   # Dashboard, Task, Course, Tag, Note
  Models/             # Task, Course, Tag, Note, User
database/migrations/  # courses, tasks, tags, notes, semesters, schedules
resources/js/
  Pages/              # Inertia pages (Dashboard, Auth, Profile)
  Components/         # Vue components
routes/web.php        # Authenticated CRUD routes
deploy/aws/           # Konfigurasi deployment AWS
```

## Catatan

- Project individu, dikembangkan mandiri.
- Fitur AI mengirim teks catatan ke provider AI; API key tidak di-commit.
