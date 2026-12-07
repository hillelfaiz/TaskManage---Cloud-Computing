# TaskManage — Coursework Task Management

Aplikasi web untuk mahasiswa mengelola mata kuliah, tugas, jadwal, catatan, dan tag
dalam satu dashboard. Versi tugas besar **Cloud Computing**: di-deploy di AWS dengan
arsitektur **Web Server (2× EC2) → Load Balancer (ALB) → Database (RDS MySQL)**.

**Stack:** Backend **PHP 8.3 + Laravel 13** · Frontend **JavaScript + Vue 3** (via Inertia.js)
· Database **MySQL 8** · Cloud **AWS (EC2 + ALB + RDS)**. *Bukan React/Next.js.*

## Fitur

- **Courses**: buat mata kuliah dengan semester, jadwal, dan dosen.
- **Tasks**: tambah, edit, hapus, selesaikan tugas; lampirkan berkas.
- **Tags**: kelola tugas dengan tag kustom.
- **Notes**: tulis catatan + format otomatis via AI (Groq).
- **Semesters**: tetapkan semester aktif & filter dashboard.
- **Dashboard**: tugas mendatang, mata kuliah, dan jadwal.
- **Auth**: register, login, verifikasi email, reset password, profil.

## Teknologi

### Ringkasan bahasa & framework

| Lapisan | Bahasa Pemrograman | Framework / Library |
|---|---|---|
| **Backend** | **PHP 8.3** | **Laravel 13** (framework utama), Inertia.js, Laravel Sanctum |
| **Frontend** | **JavaScript** (ES Modules) | **Vue 3** (Composition API + `<script setup>`), Tailwind CSS 4, Vite 8, Ziggy |
| **Database** | SQL | **MySQL 8.0** (Amazon RDS pada deployment) |
| **Web Server** | — | Nginx + PHP-FPM (Ubuntu 24.04 di EC2) |
| **Cloud** | — | AWS EC2, Application Load Balancer (ALB), Amazon RDS |

- **Backend:** PHP 8.3 dengan framework **Laravel 13** — menangani routing, autentikasi,
  validasi, ORM (Eloquent), queue, dan migrasi database.
- **Frontend:** **JavaScript** dengan framework **Vue 3** — seluruh komponen UI berupa file `.vue`.
  Tidak menggunakan React, **Next.js**, TypeScript, maupun SPA frame terpisah.
- **Jembatan backend–frontend:** **Inertia.js** memungkinkan Laravel mengirim data langsung ke
  komponen Vue tanpa perlu membangun API REST terpisah. Pola ini disebut *monolith modern*
  (bukan Next.js).

> Catatan: folder `routes/api.php` dan `app/Http/Controllers/Api/` menyediakan endpoint API
> berbasis token (Sanctum) untuk kebutuhan klien mobile, namun aplikasi web utama berjalan
> melalui Inertia + Vue 3.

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
