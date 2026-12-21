# University Library Database System

CS351 Fundamentals of Database Systems, Group 5.
A MySQL database and a Flask web application for a university library: books, copies,
students, librarians, loans, reservations and fines.

```
University-Library-System/
├── database/                 SQL scripts (run in numeric order)
│   ├── 00_create_app_user.sql    least-privilege account used by the web app
│   ├── 01_schema.sql             DDL: database + 8 tables, keys and constraints
│   ├── 02_triggers.sql           4 triggers (no double lending, fines, reservations)
│   ├── 03_sample_data.sql        sample data
│   ├── 04_views.sql              6 views (reports)
│   ├── 05_queries.sql            57 documented queries
│   ├── 06_dml_and_trigger_demo.sql   INSERT/UPDATE/DELETE + trigger demos (rolled back)
│   └── library_full.sql          scripts 01-04 and 00 in ONE file (easy import)
├── app/                      Flask front end
│   ├── app.py  db.py  config.py  hash_password.py
│   ├── requirements.txt  .env.example
│   ├── templates/                HTML pages (Jinja2)
│   └── static/style.css          CSS
└── tests/run_tests.py        33 automated test cases
```

## 1. What you need

* **MySQL 8.0.31+** (or MariaDB 10.5+). Older MySQL 8 versions work too, except two
  demo queries (`INTERSECT` / `EXCEPT` in `05_queries.sql`).
* **Python 3.10+**
* Any MySQL client: MySQL Workbench, the `mysql` command line, or phpMyAdmin.

## 2. Create the database

**Option A: command line** (from the `database` folder):

```bash
mysql -u root -p < 01_schema.sql
mysql -u root -p < 02_triggers.sql
mysql -u root -p < 03_sample_data.sql
mysql -u root -p < 04_views.sql
mysql -u root -p < 00_create_app_user.sql
```

**Option B: MySQL Workbench / phpMyAdmin:** open `library_full.sql` and run it
(Workbench: *File > Open SQL Script*, then the lightning button).

Check it worked:

```sql
USE university_library;
SELECT COUNT(*) FROM BOOK;        -- 22
SELECT * FROM v_overdue_loans;    -- 4 rows
```

> `01_schema.sql` starts with `DROP DATABASE IF EXISTS university_library;`.
> Running it again rebuilds the sample data from scratch.

## 3. Connect the web app to the database

The connection is made in `app/db.py` with PyMySQL. The settings come from `app/config.py`,
which reads environment variables or an `app/.env` file.

1. Open a terminal in the `app` folder and install the packages:

   ```bash
   python -m venv venv
   venv\Scripts\activate          # Windows      (macOS/Linux: source venv/bin/activate)
   pip install -r requirements.txt
   ```

2. Copy `.env.example` to `.env` and set your values:

   ```
   DB_HOST=127.0.0.1
   DB_PORT=3306
   DB_USER=library_app
   DB_PASSWORD=library_pass        # same password as in 00_create_app_user.sql
   DB_NAME=university_library
   SECRET_KEY=any-long-random-text
   ```

   `library_app` is created by `00_create_app_user.sql` and may only SELECT, INSERT,
   UPDATE and DELETE. Change its password in that script before real use.
   (To use `root` instead, set `DB_USER=root` and your root password.)

3. Start the app and open <http://127.0.0.1:5000>:

   ```bash
   python app.py
   ```

### Demo accounts (sample data only)

| Role      | Username   | Password       |
|-----------|------------|----------------|
| Librarian | `mohammed` | `Librarian@123`|
| Student   | `faisal`   | `Student@123`  |

Other students: noura, khalid, maha, omar, reem, yousef, lama, turki, hessa, badr, dana
(all with `Student@123`). Other librarians: laila, hamad (`Librarian@123`).

## 4. Run the automated tests

```bash
python tests/run_tests.py
```

It rebuilds the database from scripts 01-04, runs 33 test cases (database rules and
web interface) and prints PASS/FAIL. If your MySQL `root` has a password, set
`TEST_MYSQL_ARGS="-uroot -pYourPassword"` first. The app account must already exist
(`00_create_app_user.sql`).

## 5. Troubleshooting

| Message | Fix |
|---|---|
| `Access denied for user 'library_app'` | Run `00_create_app_user.sql`, and check `DB_PASSWORD` in `.env`. |
| `Can't connect to MySQL server on '127.0.0.1'` | Start the MySQL service; check `DB_PORT`. |
| `Unknown database 'university_library'` | Run `01_schema.sql` (or `library_full.sql`). |
| `INTERSECT`/`EXCEPT` syntax error | Needs MySQL 8.0.31+ / MariaDB 10.3+. Skip those two queries. |
| `cryptography` error with MySQL 8 | `pip install cryptography` (already in `requirements.txt`). |

## 6. Put it on GitHub

```bash
cd University-Library-System
git init
git add .
git commit -m "University Library database system (CS351, Group 5)"
git branch -M main
git remote add origin https://github.com/<your-user>/<your-repo>.git
git push -u origin main
```

`.gitignore` already keeps your `.env` (passwords) out of the repository.

Write in your own browser http://127.0.0.1:50000
