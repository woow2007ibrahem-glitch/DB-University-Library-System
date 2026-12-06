"""
Automated test cases for the University Library system (CS351, Group 5).

What it does
  1. Rebuilds the database from database/01..04 SQL files (needs a MySQL admin
     account; set  TEST_MYSQL_ARGS="-uroot -pYourPassword"  if root has a password).
  2. Runs 33 test cases against the database rules and against the web interface
     (Flask test client, no browser needed).
  3. Prints PASS/FAIL for each case and writes tests/test_results.json.
  4. Rebuilds the database again so the sample data is clean afterwards.

Run from the project root:   python tests/run_tests.py
"""
import json
import os
import re
import subprocess
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "app"))

import pymysql  # noqa: E402

MYSQL_ARGS = os.getenv("TEST_MYSQL_ARGS", "-uroot")
SQL_FILES = ["01_schema.sql", "02_triggers.sql", "03_sample_data.sql", "04_views.sql"]


def reset_database():
    for name in SQL_FILES:
        path = ROOT / "database" / name
        subprocess.run(f'mysql {MYSQL_ARGS} < "{path}"', shell=True, check=True)


reset_database()

import app as library_app  # noqa: E402  (imported after the DB exists)
import config  # noqa: E402

library_app.app.config["TESTING"] = True
CASES = []


def case(tcid, area, description, inputs, expected):
    def decorator(fn):
        CASES.append(dict(id=tcid, area=area, description=description, inputs=inputs,
                          expected=expected, fn=fn))
        return fn
    return decorator


def direct():
    return pymysql.connect(host=config.DB_HOST, port=config.DB_PORT, user=config.DB_USER,
                           password=config.DB_PASSWORD, database=config.DB_NAME, autocommit=True,
                           cursorclass=pymysql.cursors.DictCursor)


def sql_one(sql, args=()):
    with direct() as con, con.cursor() as cur:
        cur.execute(sql, args)
        return cur.fetchone()


def sql_all(sql, args=()):
    with direct() as con, con.cursor() as cur:
        cur.execute(sql, args)
        return cur.fetchall()


def sql_try(sql, args=()):
    """Run a statement; return (None, row_count) or (error_code, message)."""
    try:
        with direct() as con, con.cursor() as cur:
            cur.execute(sql, args)
            return None, cur.rowcount
    except pymysql.MySQLError as e:
        return e.args[0], e.args[1]


# ---- web-client helpers -------------------------------------------------
def new_client():
    return library_app.app.test_client()


def token(client):
    with client.session_transaction() as s:
        s.setdefault("_csrf", "test-token")
        return s["_csrf"]


def post(client, url, data=None, follow=True):
    data = dict(data or {})
    data["_csrf"] = token(client)
    return client.post(url, data=data, follow_redirects=follow)


def login(client, role, user, pw):
    return post(client, "/login", dict(role=role, username=user, password=pw))


def librarian():
    c = new_client()
    login(c, "librarian", "mohammed", "Librarian@123")
    return c


def student(user="faisal"):
    c = new_client()
    login(c, "student", user, "Student@123")
    return c


def flashes(resp):
    return " ".join(re.findall(r'class="flash [a-z]+"[^>]*>([^<]+)<', resp.get_data(as_text=True)))


# ==========================================================================
# DATABASE-LEVEL CASES
# ==========================================================================
@case("TC01", "Schema", "All 8 tables are created", "Query information_schema", "8 tables exist")
def _():
    n = sql_one("SELECT COUNT(*) n FROM information_schema.tables WHERE table_schema=%s AND table_type='BASE TABLE'",
                (config.DB_NAME,))["n"]
    assert n == 8, n
    return f"{n} tables found"


@case("TC02", "Data", "Sample data is loaded", "COUNT(*) on every table",
      "8 categories, 22 books, 36 copies, 12 students, 3 librarians, 35 loans, 7 fines, 9 reservations")
def _():
    t = ["CATEGORY", "BOOK", "BOOK_COPY", "STUDENT", "LIBRARIAN", "LOAN", "FINE", "RESERVATION"]
    got = [sql_one(f"SELECT COUNT(*) n FROM {x}")["n"] for x in t]
    assert got == [8, 22, 36, 12, 3, 35, 7, 9], got
    return "counts " + ", ".join(f"{a}={b}" for a, b in zip(t, got))


@case("TC03", "FR4 trigger", "Cannot lend a copy that is already borrowed",
      "INSERT LOAN for copy 3 (status Borrowed)", "Error: Loan rejected: this copy is not available")
def _():
    code, msg = sql_try("INSERT INTO LOAN (StudentID, CopyID, LibrarianID) VALUES (4410101, 3, 1)")
    assert code == 1644 and "not available" in msg, (code, msg)
    return f"Rejected (error {code}): {msg}"


@case("TC04", "FR3 trigger", "Lending an available copy marks it Borrowed",
      "INSERT LOAN for copy 9 (Available)", "Loan stored; copy 9 status = Borrowed")
def _():
    code, _ = sql_try("INSERT INTO LOAN (StudentID, CopyID, LibrarianID) VALUES (4410101, 9, 1)")
    st = sql_one("SELECT Status FROM BOOK_COPY WHERE CopyID=9")["Status"]
    assert code is None and st == "Borrowed", (code, st)
    return f"Loan stored, copy 9 status = {st}"


@case("TC05", "FR3 trigger", "On-time return frees the copy and creates no fine",
      "UPDATE the TC04 loan: ReturnDate = today", "Copy 9 Available; no fine for that loan")
def _():
    loan = sql_one("SELECT MAX(LoanID) id FROM LOAN WHERE CopyID=9")["id"]
    sql_try("UPDATE LOAN SET ReturnDate = CURDATE() WHERE LoanID=%s", (loan,))
    st = sql_one("SELECT Status FROM BOOK_COPY WHERE CopyID=9")["Status"]
    fines = sql_one("SELECT COUNT(*) n FROM FINE WHERE LoanID=%s", (loan,))["n"]
    assert st == "Available" and fines == 0, (st, fines)
    return f"Copy 9 status = {st}; fines for loan = {fines}"


@case("TC06", "FR6 trigger", "Late return creates a fine of 1 SAR per late day",
      "Loan 2026-11-01, due 2026-11-15, returned 2026-11-20", "Fine of 5.00 SAR, status Unpaid")
def _():
    sql_try("INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) "
            "VALUES (4410102, 9, 1, '2026-11-01', '2026-11-15')")
    loan = sql_one("SELECT MAX(LoanID) id FROM LOAN WHERE CopyID=9")["id"]
    sql_try("UPDATE LOAN SET ReturnDate='2026-11-20' WHERE LoanID=%s", (loan,))
    f = sql_one("SELECT Amount, PaidStatus FROM FINE WHERE LoanID=%s", (loan,))
    assert f and float(f["Amount"]) == 5.0 and f["PaidStatus"] == "Unpaid", f
    return f"Fine {f['Amount']} SAR created, status {f['PaidStatus']}"


@case("TC07", "FR5 trigger", "Cannot reserve a book that has an available copy",
      "INSERT RESERVATION for book 1 (copies available)", "Error: a copy of this book is available")
def _():
    code, msg = sql_try("INSERT INTO RESERVATION (StudentID, BookID) VALUES (4410102, 1)")
    assert code == 1644 and "available" in msg, (code, msg)
    return f"Rejected (error {code}): {msg}"


@case("TC08", "FR5 trigger", "Can reserve a book with no available copy",
      "INSERT RESERVATION for book 19 by student 4410102", "Reservation stored with status Active")
def _():
    code, _ = sql_try("INSERT INTO RESERVATION (StudentID, BookID) VALUES (4410102, 19)")
    st = sql_one("SELECT Status FROM RESERVATION WHERE StudentID=4410102 AND BookID=19")["Status"]
    assert code is None and st == "Active", (code, st)
    return f"Stored with status {st}"


@case("TC09", "FR5 trigger", "A student cannot hold two active reservations for one book",
      "Repeat the TC08 reservation", "Error: already have an active reservation")
def _():
    code, msg = sql_try("INSERT INTO RESERVATION (StudentID, BookID) VALUES (4410102, 19)")
    assert code == 1644 and "already" in msg, (code, msg)
    return f"Rejected (error {code}): {msg}"


@case("TC10", "Integrity", "Referential integrity: deleting a category that has books is blocked",
      "DELETE category 'Computer Science'", "Error 1451 (ON DELETE RESTRICT)")
def _():
    code, _ = sql_try("DELETE FROM CATEGORY WHERE CategoryName='Computer Science'")
    assert code == 1451, code
    return f"Blocked with error {code}"


@case("TC11", "CHECK", "A negative fine amount is rejected", "UPDATE FINE SET Amount = -1",
      "CHECK constraint ck_fine_amount fails")
def _():
    code, msg = sql_try("UPDATE FINE SET Amount=-1 WHERE FineID=1")
    assert code in (4025, 3819), (code, msg)
    return f"Rejected (error {code}): ck_fine_amount"


@case("TC12", "UNIQUE", "Duplicate ISBN is rejected", "INSERT BOOK with an existing ISBN",
      "Error 1062 duplicate entry")
def _():
    code, _ = sql_try("INSERT INTO BOOK (ISBN,Title,Author,CategoryID) VALUES ('978-0133970777','X','Y',1)")
    assert code == 1062, code
    return f"Rejected with error {code}"


@case("TC13", "CHECK", "Invalid copy status is rejected", "UPDATE BOOK_COPY SET Status='Broken'",
      "CHECK constraint ck_copy_status fails")
def _():
    code, _ = sql_try("UPDATE BOOK_COPY SET Status='Broken' WHERE CopyID=1")
    assert code in (4025, 3819), code
    return f"Rejected (error {code}): ck_copy_status"


@case("TC14", "CHECK", "Due date before loan date is rejected",
      "INSERT LOAN with DueDate = LoanDate - 1 day", "CHECK constraint ck_loan_dates fails")
def _():
    code, _ = sql_try("INSERT INTO LOAN (StudentID,CopyID,LibrarianID,LoanDate,DueDate) "
                      "VALUES (4410103, 10, 1, '2026-12-01', '2026-11-30')")
    assert code in (4025, 3819), code
    return f"Rejected (error {code}): ck_loan_dates"


@case("TC15", "Views", "Overdue view lists open loans past their due date",
      "SELECT * FROM v_overdue_loans", "4 rows (loans 22, 23, 24, 35)")
def _():
    rows = sql_all("SELECT LoanID FROM v_overdue_loans ORDER BY LoanID")
    ids = [r["LoanID"] for r in rows]
    assert ids == [22, 23, 24, 35], ids
    return f"{len(ids)} rows: loans {ids}"


@case("TC16", "FR7 security", "Passwords are stored as hashes, never as plain text",
      "Inspect PasswordHash of all students and librarians", "Every value starts with pbkdf2: and is >= 80 chars")
def _():
    rows = sql_all("SELECT PasswordHash h FROM STUDENT UNION ALL SELECT PasswordHash FROM LIBRARIAN")
    assert rows and all(r["h"].startswith("pbkdf2:") and len(r["h"]) >= 80 for r in rows)
    return f"{len(rows)} hashes checked, none readable"


# ==========================================================================
# INTERFACE-LEVEL CASES
# ==========================================================================
@case("TC17", "FR7 login", "Student can sign in", "faisal / Student@123 (student)",
      "Redirected to the catalogue page")
def _():
    r = login(new_client(), "student", "faisal", "Student@123")
    html = r.get_data(as_text=True)
    assert "Find a book" in html, html[:200]
    return "Catalogue page shown"


@case("TC18", "FR7 login", "Wrong password is refused", "faisal / wrong", "Message: Wrong username or password")
def _():
    r = login(new_client(), "student", "faisal", "wrong")
    assert "Wrong username or password" in r.get_data(as_text=True)
    return "Message 'Wrong username or password.' shown"


@case("TC19", "FR7 roles", "A student cannot open librarian pages", "Student requests /dashboard and /loans/new",
      "Redirected away with an access message")
def _():
    c = student()
    r = c.get("/dashboard", follow_redirects=True)
    assert "do not have access" in r.get_data(as_text=True)
    r2 = c.get("/loans/new", follow_redirects=True)
    assert "do not have access" in r2.get_data(as_text=True)
    return "Both pages refused: 'You do not have access to that page.'"


@case("TC20", "FR1 add", "Librarian adds a book", "POST /books/new with a new ISBN and title",
      "Book saved and shown in the list")
def _():
    c = librarian()
    r = post(c, "/books/new", dict(ISBN="978-1111111111", Title="Test Driven Databases", Author="A. Tester",
                                   Publisher="Test Press", PublishYear="2024", CategoryID="1"))
    assert "Book added" in r.get_data(as_text=True)
    assert sql_one("SELECT COUNT(*) n FROM BOOK WHERE ISBN='978-1111111111'")["n"] == 1
    return "Flash 'Book added.' and row present in BOOK"


@case("TC21", "FR1 update", "Librarian edits a book", "POST /books/<id>/edit with a new publisher",
      "Publisher changed in the database")
def _():
    c = librarian()
    bid = sql_one("SELECT BookID id FROM BOOK WHERE ISBN='978-1111111111'")["id"]
    post(c, f"/books/{bid}/edit", dict(ISBN="978-1111111111", Title="Test Driven Databases", Author="A. Tester",
                                       Publisher="Updated Press", PublishYear="2024", CategoryID="1"))
    pub = sql_one("SELECT Publisher p FROM BOOK WHERE BookID=%s", (bid,))["p"]
    assert pub == "Updated Press", pub
    return f"Publisher = {pub}"


@case("TC22", "FR1 delete", "Librarian deletes a book with no copies; a book with copies is protected",
      "Delete the new book, then delete book 1", "First deleted; second refused")
def _():
    c = librarian()
    bid = sql_one("SELECT BookID id FROM BOOK WHERE ISBN='978-1111111111'")["id"]
    r1 = post(c, f"/books/{bid}/delete")
    gone = sql_one("SELECT COUNT(*) n FROM BOOK WHERE BookID=%s", (bid,))["n"] == 0
    r2 = post(c, "/books/1/delete")
    kept = sql_one("SELECT COUNT(*) n FROM BOOK WHERE BookID=1")["n"] == 1
    assert gone and kept and "cannot be deleted" in r2.get_data(as_text=True)
    return "New book deleted; book 1 kept with message 'cannot be deleted because other records still refer to it'"


@case("TC23", "FR2 register", "Librarian registers a student who can then sign in",
      "POST /students/new (ID 4410199), then sign in as that student", "Student saved; login succeeds")
def _():
    c = librarian()
    post(c, "/students/new", dict(StudentID="4410199", FullName="Test Student", Email="test@student.example.edu",
                                  Phone="0550000000", Username="teststudent", Password="Test@12345"))
    assert sql_one("SELECT COUNT(*) n FROM STUDENT WHERE StudentID=4410199")["n"] == 1
    r = login(new_client(), "student", "teststudent", "Test@12345")
    assert "Find a book" in r.get_data(as_text=True)
    return "Row stored with hashed password; new account signs in"


@case("TC24", "FR2 update", "Librarian updates a student's phone", "POST /students/4410199/edit Phone=0551111111",
      "Phone changed")
def _():
    c = librarian()
    post(c, "/students/4410199/edit", dict(FullName="Test Student", Email="test@student.example.edu",
                                           Phone="0551111111", Username="teststudent", Password=""))
    ph = sql_one("SELECT Phone p FROM STUDENT WHERE StudentID=4410199")["p"]
    assert ph == "0551111111", ph
    return f"Phone = {ph}"


@case("TC25", "FR3/FR4 loan", "Librarian lends an available copy; the same copy cannot be lent again",
      "POST /loans/new copy 10 twice", "First saved; second rejected by the trigger")
def _():
    c = librarian()
    r1 = post(c, "/loans/new", dict(StudentID="4410199", CopyID="10"))
    assert "Loan recorded" in r1.get_data(as_text=True)
    r2 = post(c, "/loans/new", dict(StudentID="4410101", CopyID="10"))
    assert "not available" in r2.get_data(as_text=True)
    return "1st: 'Loan recorded.' 2nd: 'Loan rejected: this copy is not available (FR4).'"


@case("TC26", "FR3/FR6 return", "Returning an overdue loan creates the fine automatically",
      "POST /loans/22/return (due 2026-11-13)", "Fine = days late x 1 SAR")
def _():
    c = librarian()
    r = post(c, "/loans/22/return")
    days = (date.today() - date(2026, 11, 13)).days
    f = sql_one("SELECT Amount a FROM FINE WHERE LoanID=22")
    assert f and float(f["a"]) == float(days), (f, days)
    return f"{days} days late -> fine {f['a']} SAR; message: {flashes(r)}"


@case("TC27", "FR6 fines", "Librarian marks a fine as paid", "POST /fines/4/paid Status=Paid", "PaidStatus = Paid")
def _():
    c = librarian()
    post(c, "/fines/4/paid", dict(Status="Paid"))
    s = sql_one("SELECT PaidStatus p FROM FINE WHERE FineID=4")["p"]
    assert s == "Paid", s
    return f"FineID 4 PaidStatus = {s}"


@case("TC28", "FR5 reserve", "Student reserves a fully borrowed book and then cancels it",
      "Student 4410106 reserves book 12, then cancels", "Active reservation created, then Cancelled")
def _():
    c = student("reem")
    r = post(c, "/reserve/12")
    assert "Reservation placed" in r.get_data(as_text=True)
    rid = sql_one("SELECT ReservationID id FROM RESERVATION WHERE StudentID=4410106 AND BookID=12")["id"]
    post(c, f"/my/reservations/{rid}/cancel")
    st = sql_one("SELECT Status s FROM RESERVATION WHERE ReservationID=%s", (rid,))["s"]
    assert st == "Cancelled", st
    return "Reserved (Active) then cancelled (Cancelled)"


@case("TC29", "FR5 reserve", "Student cannot reserve a book that is on the shelf", "Student POST /reserve/1",
      "Message: a copy of this book is available")
def _():
    r = post(student("reem"), "/reserve/1")
    assert "available" in r.get_data(as_text=True)
    return "Refused: " + flashes(r)


@case("TC30", "FR7 privacy", "A student sees only their own loans", "Student faisal opens /my/loans",
      "Number of rows equals his loans in LOAN (4410101)")
def _():
    r = student("faisal").get("/my/loans")
    html = r.get_data(as_text=True)
    shown = html.count('class="shelf-label"')
    real = sql_one("SELECT COUNT(*) n FROM LOAN WHERE StudentID=4410101")["n"]
    assert shown == real, (shown, real)
    return f"{shown} rows shown = {real} loans in the database"


@case("TC31", "Security", "Requests without a CSRF token are rejected", "POST /books/1/delete without _csrf",
      "HTTP 400")
def _():
    c = librarian()
    r = c.post("/books/1/delete", data={})
    assert r.status_code == 400, r.status_code
    return f"HTTP {r.status_code}"


@case("TC32", "Security", "SQL injection text is treated as data",
      "Login username  ' OR '1'='1 ;  catalogue search  ' OR 1=1 --", "Login refused; search returns no books")
def _():
    r = login(new_client(), "student", "' OR '1'='1", "x")
    assert "Wrong username or password" in r.get_data(as_text=True)
    c = student()
    r2 = c.get("/catalog", query_string={"q": "' OR 1=1 --"})
    assert "No book matches" in r2.get_data(as_text=True)
    return "Login refused; search shows 'No book matches your search.'"


@case("TC33", "FR8 reports", "Reports page shows overdue, most borrowed and unpaid fines",
      "Librarian opens /reports", "HTTP 200 and the three report sections")
def _():
    r = librarian().get("/reports")
    html = r.get_data(as_text=True)
    assert r.status_code == 200 and all(x in html for x in ("Overdue loans", "Most borrowed books", "Unpaid fines"))
    return "HTTP 200; sections Overdue loans, Most borrowed books, Unpaid fines present"


# ==========================================================================
def main():
    results, failed = [], 0
    for c in CASES:
        try:
            actual, status = c["fn"](), "PASS"
        except Exception as exc:  # noqa: BLE001
            actual, status = f"{type(exc).__name__}: {exc}", "FAIL"
            failed += 1
        results.append({k: c[k] for k in ("id", "area", "description", "inputs", "expected")}
                       | {"actual": actual, "status": status})
        print(f"{c['id']}  {status}  {c['description']}\n        -> {actual}")
    (ROOT / "tests" / "test_results.json").write_text(json.dumps(results, indent=1))
    print(f"\n{len(CASES) - failed} of {len(CASES)} test cases passed.")
    reset_database()
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
