# Deployment TaskManage ke AWS

Panduan langkah demi langkah. Target arsitektur:

```
Internet
   │
   ▼
Application Load Balancer (public subnet, 2 AZ)
   │        │
   ▼        ▼
EC2 web-1  EC2 web-2      (private subnet, Nginx + PHP 8.3-FPM)
   └────┬────┘
        ▼
Amazon RDS MySQL 8        (private subnet)
```

Region: `ap-southeast-2` (Sydney, Australia). Sesuaikan semua `<...>`.

> **Biaya:** ALB ~$16–18/bln (tidak ada free tier), RDS `db.t3.micro` free (Single-AZ),
> EC2 `t3.micro` 750 jam/bulan. **Set Billing Alarm $10** dan hapus resource setelah demo.

---

## Prasyarat

1. Akun AWS (trial).
2. Repo GitHub publik berisi project ini (sudah ada).
3. IAM user dengan MFA (jangan pakai root untuk sehari-hari).

---

## Langkah 1 — VPC & Security Group

1. Buat **VPC** `10.0.0.0/16` dengan DNS hostnames & DNS resolution ON.
2. **Subnet**:
   - Public: `10.0.1.0/24` (AZ-a), `10.0.2.0/24` (AZ-b) → untuk ALB.
   - Private: `10.0.10.0/24` (AZ-a), `10.0.11.0/24` (AZ-b) → untuk EC2.
   - Private DB: `10.0.20.0/24` (AZ-a), `10.0.21.0/24` (AZ-b) → untuk RDS.
3. **Internet Gateway** di VPC; route table public → IGW (`0.0.0.0/0`).
4. **Security Group**:
   - `sg-alb`: inbound HTTP 80 dari dunia; HTTPS 443 bila pakai ACM.
   - `sg-web`: inbound HTTP **80 dari `sg-alb`** (bukan dari internet).
   - `sg-db`: inbound MySQL **3306 dari `sg-web`**.

> Akses ke EC2 memakai **SSM Session Manager** (tanpa SSH / tanpa IP publik).

---

## Langkah 2 — Amazon RDS (Database) — mulai duluan

RDS butuh ±10–15 menit untuk tersedia, jadi buat lebih dulu.

1. RDS → **Create database** → **MySQL 8.0**.
2. Template: **Free tier** / Dev/Test. Instance `db.t3.micro`.
3. Multi-AZ: **No** (hemat). Storage 20 GB gp3.
4. **DB instance identifier**: `taskmanage-db`
   **Master username**: `admin`
   **Master password**: `<password-kuat>` (simpan!)
   **Initial database name**: `taskmanage`
5. VPC & security group `sg-db`, Public access: **No**.
6. Catat **endpoint** setelah Ready.

Template `.env` siap di: [`./.env.production.example`](./.env.production.example).

---

## Langkah 3 — SSM Parameter (isi `.env` produksi)

1. Systems Manager → Parameter Store → Create parameter.
2. Name: `/taskmanage/production/env`, Type: **SecureString**.
3. Value: isi lengkap file `.env.production.example` yang sudah kamu isi
   (APP_KEY dari `php artisan key:generate --show` di lokal, DB_HOST = endpoint RDS, dsb).

---

## Langkah 4 — IAM role untuk EC2

Buat role `TaskManageEC2Role` dengan policy:
- `AmazonSSMManagedInstanceCore` (akses SSM)
- AWS managed atau custom:
  ```json
  {
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Action": ["ssm:GetParameter", "kms:Decrypt"],
      "Resource": "*"
    }]
  }
  ```
Kaitkan role ini ke instance profile EC2 kecuali root (lihat Langkah 5).

---

## Langkah 5 — EC2 Web Server

1. **Launch instance**: Ubuntu Server 24.04 LTS, `t3.micro` (atau `t4g.micro` ARM).
2. Network: VPC & **subnet private AZ-a**, IAM role `TaskManageEC2Role`,
   Security group `sg-web`. **Tanpa public IP**.
3. Advanced details → **User data**: tempel isi [`./user-data.sh`](./user-data.sh)
   (sesuaikan `REPO_URL`, `AWS_REGION`, `SSM_ENV_PARAM`).
4. Launch. Pantau log: SSM → Session Manager → masuk instance →
   `tail -f /var/log/cloud-init-output.log`.
5. Setelah instalasi selesai, siapkan `.env` & migrasi **sekali**:
   ```bash
   cd /var/www/taskmanage
   # .env sudah dibuat user-data dari SSM
   sudo -u www-data php artisan migrate --force
   ```
6. **Buat AMI** dari instance ini (EC2 → Actions → Image → Create image) supaya
   instance 2 identik dalam hitungan detik.

7. **Launch instance 2** dari AMI tersebut di **subnet private AZ-b**, `sg-web`, IAM role.

> Alternatif: pakai **Auto Scaling Group** desired=2 dgn launch template + user data
> (maka cukup 1 sistem, nilai tambah untuk laporan).

---

## Langkah 6 — Application Load Balancer

1. EC2 → Load Balancers → Create **Application Load Balancer**, Internet-facing.
2. Mapping: **kedua public subnet** (AZ-a, AZ-b), Security group `sg-alb`.
3. Listener HTTP :80 → **target group** baru:
   - Target type: Instance, HTTP :80, health check path `/login` (kode 200).
   - Link ke AMI kedua instance. Tunggu status **healthy**.
4. Catat **DNS name** ALB. Buka di browser → halaman login TaskManage tampil.

---

## Langkah 7 — Pengujian & bukti

| Uji | Cara | Bukti untuk laporan |
|---|---|---|
| Akses app | Buka ALB DNS | Screenshot halaman utama/login |
| Database simpan | Buat user & tugas via UI | `SELECT * FROM users; SELECT * FROM tasks;` di RDS |
| Database ambil | Reload dashboard | Data muncul lagi |
| **Load balancing** | `curl -sI http://<ALB>/login \| grep X-Served-By` berulang | Header berganti (`web-1`/`web-2`) |
| Failover | Stop 1 EC2 → app tetap jalan | Health check & akses tetap 200 |

Untuk akun demo terverifikasi (karena `MAIL_MAILER=log`):
```bash
cd /var/www/taskmanage
sudo -u www-data php artisan tinker --execute="\App\Models\User::where('email','<email>')->update(['email_verified_at'=>now()]);"
```

---

## Langkah 8 — Teardown (setelah demo)

Hapus: ALB → target group → EC2 (kedua) → AMI/snapshot → RDS → SSM param.
Cek Cost Explorer kembali ~$0.

---

## Troubleshooting

| Gejala | Solusi |
|---|---|
| 502 Bad Gateway | PHP-FPM mati / socket salah: `systemctl status php8.3-fpm`, `nginx -t` |
| 419 Page Expired (CSRF) | `TRUSTED_PROXIES=*` & `APP_URL` sesuai ALB DNS |
| Login tidak nyambung antar instance | Pastikan `SESSION_DRIVER=database` & `.env` identik |
| Migrasi tidak jalan | Jalankan manual di 1 instance; jangan auto di user-data |
| Target group unhealthy | Health check path `/login` harus 200, bukan redirect; cek SG `sg-web` mengizinkan 80 dari `sg-alb` |
