# Revenue Intelligence System Stage 2 — Deployment Guide
## Deploy Your PostgreSQL Database to the Cloud in Under 10 Minutes

---

## Option A: Deploy on Supabase (Recommended — Free Tier)

Supabase is the preferred platform because it gives you:
- Hosted PostgreSQL 15
- Built-in Row-Level Security (RLS) UI
- Auto-generated REST API (bonus for judges to explore)
- SQL Editor in the browser — no client needed

### Step 1: Create a Supabase Project

1. Go to [https://supabase.com](https://supabase.com) and sign in (or sign up free)
2. Click **New Project**
3. Fill in:
   - **Project name:** `revenue-intelligence-system-stage-2`
   - **Database password:** `Legacy@RIS2026`
   - **Region:** Choose the region closest to Nigeria (e.g., `eu-west-2 London` or `us-east-1`)
4. Click **Create new project** — wait ~2 minutes for provisioning

### Step 2: Open the SQL Editor

1. In the left sidebar, click **SQL Editor**
2. Click **New query**

### Step 3: Run the Schema (DDL)

1. Open `sql/schema.sql` from this repository
2. Copy the **entire file contents**
3. Paste into the Supabase SQL Editor
4. Click **Run** (or press `Ctrl+Enter`)
5. You should see: `Success. No rows returned` — all entities created

### Step 4: Load Views, Queries & Stored Procedures

1. Click **New query** to open a fresh editor tab
2. Open `sql/views_and_functions.sql`, copy all contents
3. Paste and click **Run**
4. Verify views and functions exist.

### Step 5: Load Seed Data

1. Click **New query** again
2. Open `sql/seed_data.sql`, copy all contents
3. Paste and click **Run**
4. You should see: `Success. No rows returned`
5. Verify: run `SELECT COUNT(*) FROM accounts;` and `SELECT COUNT(*) FROM deals;` → should match seed requirements.

### Step 6: Run the Demo Script

1. Open `sql/analytical_queries.sql`
2. Run each section one at a time in the SQL Editor
3. All sections should return data — the database is fully operational

### Step 7: Get Your Connection Credentials for Judges

In Supabase:
1. Go to **Project Settings** → **Database**
2. Scroll to **Connection string** → copy the `URI` format. (e.g., `postgresql://postgres:Legacy@RIS2026@db.hgbuidcmtwmkdyqqjfiq.supabase.co:5432/postgres`)

3. Also collect:
   - **Host:** `db.hgbuidcmtwmkdyqqjfiq.supabase.co`
   - **Port:** `5432`
   - **Database:** `postgres`
   - **User:** `postgres`
   - **Password:** `Legacy@RIS2026`

4. Share these with judges along with a **read-only role** (optional but recommended):
   ```sql
   CREATE USER judge_reader WITH PASSWORD 'rhdc_judge_2026';
   GRANT USAGE ON SCHEMA public TO judge_reader;
   GRANT SELECT ON ALL TABLES IN SCHEMA public TO judge_reader;
   ```

---

## Connecting with SQL Clients

### DBeaver (recommended — free)
1. Download at [dbeaver.io](https://dbeaver.io)
2. New Connection → PostgreSQL
3. Fill in Host, Port, Database, Username, Password
4. Test Connection → Finish

### TablePlus (macOS/Windows)
1. New Connection → PostgreSQL
2. Paste the connection URI directly
3. Connect

### psql (command line)
```bash
psql "postgresql://postgres:Legacy@RIS2026@db.hgbuidcmtwmkdyqqjfiq.supabase.co:5432/postgres"

# Once connected, run the demo:
\i sql/analytical_queries.sql
```

---

## Submission Credentials Template

Include this in your submission email:

```
Project Name  : Revenue Intelligence System Stage 2
Submitted By  : Achara Franklyn | acharafranklyn@gmail.com
Platform      : Supabase
Host          : db.hgbuidcmtwmkdyqqjfiq.supabase.co
Port          : 5432
Database      : postgres
Username      : postgres
Password      : Legacy@RIS2026
Full URI      : postgresql://postgres:Legacy@RIS2026@db.hgbuidcmtwmkdyqqjfiq.supabase.co:5432/postgres

Files in repo:
  sql/                   — PostgreSQL scripts
    schema.sql
    views_and_functions.sql
    seed_data.sql
    analytical_queries.sql
  diagrams/
    erd.svg
  guide/
    Project_Description.docx
    deployment_guide.md
  README.md
```

---

*Good luck! Integrity > Everything | Quality > Size*
