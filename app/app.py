"""
University Library - web interface (CS351, Group 5)

A small Flask application that sits on top of the `university_library` MySQL
database. It covers add / retrieve / update / delete for all 8 tables and has
two roles (FR7):  librarian (manages everything)  and  student (search,
reserve, see own loans / reservations / fines).

Run:  python app.py      ->  http://127.0.0.1:5000
"""
import re
import secrets
from datetime import date
from functools import wraps

import pymysql
from flask import (Flask, abort, flash, redirect, render_template, request,
                   session, url_for)
from werkzeug.security import check_password_hash, generate_password_hash

import config
import db

app = Flask(__name__)
app.config["SECRET_KEY"] = config.SECRET_KEY
app.teardown_appcontext(db.close_db)

BOOK_STATUSES = ["Available", "Lost"]            # 'Borrowed' is set only by a loan
RES_STATUSES = ["Active", "Fulfilled", "Cancelled"]


# --------------------------------------------------------------------------
# Security helpers: CSRF token, login / role checks, friendly DB errors
# --------------------------------------------------------------------------
@app.before_request
def csrf_protect():
    if request.method == "POST":
        token = session.get("_csrf")
        if not token or token != request.form.get("_csrf"):
            abort(400, "Invalid or missing CSRF token. Reload the page and try again.")


@app.context_processor
def inject_globals():
    def csrf_token():
        if "_csrf" not in session:
            session["_csrf"] = secrets.token_hex(16)
        return session["_csrf"]
    return dict(csrf_token=csrf_token, today=date.today())


def login_required(role=None):
    def decorator(view):
        @wraps(view)
        def wrapper(*args, **kwargs):
            if "role" not in session:
                return redirect(url_for("login"))
            if role and session["role"] != role:
                flash("You do not have access to that page.", "error")
                return redirect(url_for("home"))
            return view(*args, **kwargs)
        return wrapper
    return decorator


def hash_pw(password):
    """PBKDF2-SHA256 hash (portable; never store plain passwords - FR7)."""
    return generate_password_hash(password, method="pbkdf2:sha256")


def friendly(err):
    """Turn a MySQL error into a message a user can act on."""
    code = err.args[0] if err.args else 0
    msg = err.args[1] if len(err.args) > 1 else str(err)
    if code == 1062:
        key = re.search(r"for key '([^']+)'", msg)
        return "That value already exists" + (f" ({key.group(1).split('.')[-1]} must be unique)." if key else ".")
    if code == 1451:
        return "This record cannot be deleted because other records still refer to it."
    if code == 1452:
        return "A selected record does not exist."
    if code in (4025, 3819):
        return "A value is not allowed by a rule (for example a date or status check)."
    if code == 1644:                      # SIGNAL from our triggers: message is already readable
        return msg
    return f"Database error: {msg}"


def write(sql, args, ok_message):
    """Run a write statement, flash the outcome, return True on success."""
    try:
        db.execute(sql, args)
        flash(ok_message, "ok")
        return True
    except pymysql.MySQLError as err:
        flash(friendly(err), "error")
        return False


def page_args(*names):
    return {n: request.args.get(n, "").strip() for n in names}


# --------------------------------------------------------------------------
# Authentication (FR7)
# --------------------------------------------------------------------------
@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        role = request.form.get("role", "student")
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        if role == "librarian":
            user = db.query_one("SELECT LibrarianID AS id, FullName, PasswordHash "
                                "FROM LIBRARIAN WHERE Username = %s", (username,))
        else:
            role = "student"
            user = db.query_one("SELECT StudentID AS id, FullName, PasswordHash "
                                "FROM STUDENT WHERE Username = %s", (username,))
        if user and check_password_hash(user["PasswordHash"], password):
            session.clear()
            session.update(role=role, uid=user["id"], name=user["FullName"])
            return redirect(url_for("home"))
        flash("Wrong username or password.", "error")
    return render_template("login.html")


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    flash("You have been signed out.", "ok")
    return redirect(url_for("login"))


@app.route("/")
@login_required()
def home():
    if session["role"] == "librarian":
        return redirect(url_for("dashboard"))
    return redirect(url_for("catalog"))


# ==========================================================================
# LIBRARIAN AREA
# ==========================================================================
@app.route("/dashboard")
@login_required("librarian")
def dashboard():
    stats = db.query_one("""
        SELECT (SELECT COUNT(*) FROM BOOK)                                   AS titles,
               (SELECT COUNT(*) FROM BOOK_COPY)                              AS copies,
               (SELECT COUNT(*) FROM BOOK_COPY WHERE Status='Available')     AS available,
               (SELECT COUNT(*) FROM LOAN WHERE ReturnDate IS NULL)          AS open_loans,
               (SELECT COUNT(*) FROM v_overdue_loans)                        AS overdue,
               (SELECT COALESCE(SUM(Amount),0) FROM FINE WHERE PaidStatus='Unpaid') AS unpaid,
               (SELECT COUNT(*) FROM STUDENT)                                AS students,
               (SELECT COUNT(*) FROM CATEGORY)                               AS categories,
               (SELECT COUNT(*) FROM RESERVATION WHERE Status='Active')      AS reservations
    """)
    overdue = db.query_all("SELECT * FROM v_overdue_loans ORDER BY DaysOverdue DESC LIMIT 6")
    recent = db.query_all("SELECT * FROM v_active_loans ORDER BY LoanDate DESC, LoanID DESC LIMIT 6")
    return render_template("dashboard.html", stats=stats, overdue=overdue, recent=recent)


# ---------------------------- Books (FR1) ---------------------------------
def book_form_fields(book=None):
    cats = db.query_all("SELECT CategoryID, CategoryName FROM CATEGORY ORDER BY CategoryName")
    b = book or {}
    return [
        dict(name="ISBN", label="ISBN", value=b.get("ISBN", ""), required=True, maxlength=17),
        dict(name="Title", label="Title", value=b.get("Title", ""), required=True, maxlength=150),
        dict(name="Author", label="Author", value=b.get("Author", ""), required=True, maxlength=100),
        dict(name="Publisher", label="Publisher", value=b.get("Publisher") or "", maxlength=100),
        dict(name="PublishYear", label="Publish year", type="number", value=b.get("PublishYear") or "",
             min=1400, max=2100),
        dict(name="CategoryID", label="Category", type="select", required=True,
             value=b.get("CategoryID", ""), options=[(c["CategoryID"], c["CategoryName"]) for c in cats]),
    ]


def book_values():
    f = request.form
    year = f.get("PublishYear", "").strip()
    return (f["ISBN"].strip(), f["Title"].strip(), f["Author"].strip(),
            f.get("Publisher", "").strip() or None, int(year) if year else None, int(f["CategoryID"]))


@app.route("/books")
@login_required("librarian")
def books():
    a = page_args("q", "category")
    sql, args = "SELECT * FROM v_available_books WHERE 1=1", []
    if a["q"]:
        sql += " AND (Title LIKE %s OR Author LIKE %s OR ISBN LIKE %s)"
        args += [f"%{a['q']}%"] * 3
    if a["category"]:
        sql += " AND CategoryID = %s"
        args.append(a["category"])
    rows = db.query_all(sql + " ORDER BY Title", args)
    cats = db.query_all("SELECT CategoryID, CategoryName FROM CATEGORY ORDER BY CategoryName")
    return render_template("books.html", books=rows, cats=cats, a=a)


@app.route("/books/new", methods=["GET", "POST"])
@login_required("librarian")
def book_new():
    if request.method == "POST":
        if write("INSERT INTO BOOK (ISBN, Title, Author, Publisher, PublishYear, CategoryID) "
                 "VALUES (%s,%s,%s,%s,%s,%s)", book_values(), "Book added. Now add its physical copies."):
            new_id = db.query_one("SELECT BookID FROM BOOK WHERE ISBN=%s", (request.form["ISBN"].strip(),))
            return redirect(url_for("book_detail", book_id=new_id["BookID"]))
    return render_template("form.html", title="Add a book", fields=book_form_fields(),
                           cancel=url_for("books"), submit="Add book")


@app.route("/books/<int:book_id>/edit", methods=["GET", "POST"])
@login_required("librarian")
def book_edit(book_id):
    book = db.query_one("SELECT * FROM BOOK WHERE BookID=%s", (book_id,)) or abort(404)
    if request.method == "POST":
        if write("UPDATE BOOK SET ISBN=%s, Title=%s, Author=%s, Publisher=%s, PublishYear=%s, "
                 "CategoryID=%s WHERE BookID=%s", book_values() + (book_id,), "Book updated."):
            return redirect(url_for("book_detail", book_id=book_id))
        book = {**book, **request.form}
    return render_template("form.html", title=f"Edit: {book['Title']}", fields=book_form_fields(book),
                           cancel=url_for("book_detail", book_id=book_id), submit="Save changes")


@app.route("/books/<int:book_id>")
@login_required("librarian")
def book_detail(book_id):
    book = db.query_one("SELECT * FROM v_available_books WHERE BookID=%s", (book_id,)) or abort(404)
    copies = db.query_all("""
        SELECT bc.CopyID, bc.ShelfLocation, bc.Status, s.FullName AS Borrower, l.DueDate
        FROM BOOK_COPY bc
        LEFT JOIN LOAN l    ON l.CopyID = bc.CopyID AND l.ReturnDate IS NULL
        LEFT JOIN STUDENT s ON s.StudentID = l.StudentID
        WHERE bc.BookID=%s ORDER BY bc.CopyID""", (book_id,))
    return render_template("book_detail.html", book=book, copies=copies, statuses=BOOK_STATUSES)


@app.route("/books/<int:book_id>/delete", methods=["POST"])
@login_required("librarian")
def book_delete(book_id):
    if write("DELETE FROM BOOK WHERE BookID=%s", (book_id,), "Book deleted."):
        return redirect(url_for("books"))
    return redirect(url_for("book_detail", book_id=book_id))


@app.route("/books/<int:book_id>/copies", methods=["POST"])
@login_required("librarian")
def copy_add(book_id):
    write("INSERT INTO BOOK_COPY (BookID, ShelfLocation) VALUES (%s,%s)",
          (book_id, request.form.get("ShelfLocation", "").strip() or None), "Copy added.")
    return redirect(url_for("book_detail", book_id=book_id))


@app.route("/copies/<int:copy_id>/status", methods=["POST"])
@login_required("librarian")
def copy_status(copy_id):
    copy = db.query_one("SELECT BookID, Status FROM BOOK_COPY WHERE CopyID=%s", (copy_id,)) or abort(404)
    new = request.form.get("Status")
    if copy["Status"] == "Borrowed":
        flash("A borrowed copy changes status when it is returned.", "error")
    elif new in BOOK_STATUSES:
        write("UPDATE BOOK_COPY SET Status=%s WHERE CopyID=%s", (new, copy_id), "Copy status updated.")
    return redirect(url_for("book_detail", book_id=copy["BookID"]))


@app.route("/copies/<int:copy_id>/delete", methods=["POST"])
@login_required("librarian")
def copy_delete(copy_id):
    copy = db.query_one("SELECT BookID FROM BOOK_COPY WHERE CopyID=%s", (copy_id,)) or abort(404)
    write("DELETE FROM BOOK_COPY WHERE CopyID=%s", (copy_id,), "Copy deleted.")
    return redirect(url_for("book_detail", book_id=copy["BookID"]))


# ------------------------- Categories (FR1) -------------------------------
@app.route("/categories", methods=["GET", "POST"])
@login_required("librarian")
def categories():
    if request.method == "POST":
        write("INSERT INTO CATEGORY (CategoryName, Description) VALUES (%s,%s)",
              (request.form["CategoryName"].strip(), request.form.get("Description", "").strip() or None),
              "Category added.")
        return redirect(url_for("categories"))
    rows = db.query_all("""SELECT c.*, COUNT(b.BookID) AS Titles FROM CATEGORY c
                           LEFT JOIN BOOK b ON b.CategoryID=c.CategoryID
                           GROUP BY c.CategoryID, c.CategoryName, c.Description ORDER BY c.CategoryName""")
    return render_template("categories.html", categories=rows)


@app.route("/categories/<int:cat_id>/edit", methods=["GET", "POST"])
@login_required("librarian")
def category_edit(cat_id):
    cat = db.query_one("SELECT * FROM CATEGORY WHERE CategoryID=%s", (cat_id,)) or abort(404)
    if request.method == "POST":
        if write("UPDATE CATEGORY SET CategoryName=%s, Description=%s WHERE CategoryID=%s",
                 (request.form["CategoryName"].strip(), request.form.get("Description", "").strip() or None,
                  cat_id), "Category updated."):
            return redirect(url_for("categories"))
    fields = [dict(name="CategoryName", label="Name", value=cat["CategoryName"], required=True, maxlength=60),
              dict(name="Description", label="Description", value=cat["Description"] or "", maxlength=200)]
    return render_template("form.html", title=f"Edit category: {cat['CategoryName']}", fields=fields,
                           cancel=url_for("categories"), submit="Save changes")


@app.route("/categories/<int:cat_id>/delete", methods=["POST"])
@login_required("librarian")
def category_delete(cat_id):
    write("DELETE FROM CATEGORY WHERE CategoryID=%s", (cat_id,), "Category deleted.")
    return redirect(url_for("categories"))


# --------------------------- Students (FR2) -------------------------------
def student_fields(s=None, creating=False):
    s = s or {}
    fields = []
    if creating:
        fields.append(dict(name="StudentID", label="University ID", type="number", value=s.get("StudentID", ""),
                           required=True))
    fields += [
        dict(name="FullName", label="Full name", value=s.get("FullName", ""), required=True, maxlength=100),
        dict(name="Email", label="Email", type="email", value=s.get("Email", ""), required=True, maxlength=100),
        dict(name="Phone", label="Phone", value=s.get("Phone") or "", maxlength=20),
        dict(name="Username", label="Username", value=s.get("Username", ""), required=True, maxlength=40),
        dict(name="Password", label="Password" + ("" if creating else " (leave empty to keep)"),
             type="password", required=creating),
    ]
    return fields


@app.route("/students")
@login_required("librarian")
def students():
    q = request.args.get("q", "").strip()
    sql, args = "SELECT s.Email, s.Phone, s.Username, v.* FROM v_student_summary v JOIN STUDENT s USING (StudentID)", []
    if q:
        sql += " WHERE v.FullName LIKE %s OR CAST(v.StudentID AS CHAR) LIKE %s"
        args = [f"%{q}%"] * 2
    return render_template("students.html", students=db.query_all(sql + " ORDER BY v.FullName", args), q=q)


@app.route("/students/new", methods=["GET", "POST"])
@login_required("librarian")
def student_new():
    if request.method == "POST":
        f = request.form
        if write("INSERT INTO STUDENT (StudentID, FullName, Email, Phone, Username, PasswordHash) "
                 "VALUES (%s,%s,%s,%s,%s,%s)",
                 (int(f["StudentID"]), f["FullName"].strip(), f["Email"].strip(), f.get("Phone", "").strip() or None,
                  f["Username"].strip(), hash_pw(f["Password"])), "Student registered."):
            return redirect(url_for("students"))
    return render_template("form.html", title="Register a student", fields=student_fields(creating=True),
                           cancel=url_for("students"), submit="Register student")


@app.route("/students/<int:sid>/edit", methods=["GET", "POST"])
@login_required("librarian")
def student_edit(sid):
    s = db.query_one("SELECT * FROM STUDENT WHERE StudentID=%s", (sid,)) or abort(404)
    if request.method == "POST":
        f = request.form
        sql = "UPDATE STUDENT SET FullName=%s, Email=%s, Phone=%s, Username=%s"
        args = [f["FullName"].strip(), f["Email"].strip(), f.get("Phone", "").strip() or None, f["Username"].strip()]
        if f.get("Password"):
            sql += ", PasswordHash=%s"
            args.append(hash_pw(f["Password"]))
        if write(sql + " WHERE StudentID=%s", args + [sid], "Student updated."):
            return redirect(url_for("students"))
    return render_template("form.html", title=f"Edit student {sid}", fields=student_fields(s),
                           cancel=url_for("students"), submit="Save changes")


@app.route("/students/<int:sid>/delete", methods=["POST"])
@login_required("librarian")
def student_delete(sid):
    write("DELETE FROM STUDENT WHERE StudentID=%s", (sid,), "Student deleted.")
    return redirect(url_for("students"))


# -------------------------- Librarians (FR7) ------------------------------
def librarian_fields(lb=None, creating=False):
    lb = lb or {}
    return [
        dict(name="FullName", label="Full name", value=lb.get("FullName", ""), required=True, maxlength=100),
        dict(name="Email", label="Email", type="email", value=lb.get("Email", ""), required=True, maxlength=100),
        dict(name="Username", label="Username", value=lb.get("Username", ""), required=True, maxlength=40),
        dict(name="Password", label="Password" + ("" if creating else " (leave empty to keep)"),
             type="password", required=creating),
    ]


@app.route("/librarians")
@login_required("librarian")
def librarians():
    rows = db.query_all("""SELECT lb.LibrarianID, lb.FullName, lb.Email, lb.Username, COUNT(l.LoanID) AS LoansIssued
                           FROM LIBRARIAN lb LEFT JOIN LOAN l ON l.LibrarianID = lb.LibrarianID
                           GROUP BY lb.LibrarianID, lb.FullName, lb.Email, lb.Username ORDER BY lb.FullName""")
    return render_template("librarians.html", librarians=rows)


@app.route("/librarians/new", methods=["GET", "POST"])
@login_required("librarian")
def librarian_new():
    if request.method == "POST":
        f = request.form
        if write("INSERT INTO LIBRARIAN (FullName, Email, Username, PasswordHash) VALUES (%s,%s,%s,%s)",
                 (f["FullName"].strip(), f["Email"].strip(), f["Username"].strip(),
                  hash_pw(f["Password"])), "Librarian added."):
            return redirect(url_for("librarians"))
    return render_template("form.html", title="Add a librarian", fields=librarian_fields(creating=True),
                           cancel=url_for("librarians"), submit="Add librarian")


@app.route("/librarians/<int:lid>/edit", methods=["GET", "POST"])
@login_required("librarian")
def librarian_edit(lid):
    lb = db.query_one("SELECT * FROM LIBRARIAN WHERE LibrarianID=%s", (lid,)) or abort(404)
    if request.method == "POST":
        f = request.form
        sql = "UPDATE LIBRARIAN SET FullName=%s, Email=%s, Username=%s"
        args = [f["FullName"].strip(), f["Email"].strip(), f["Username"].strip()]
        if f.get("Password"):
            sql += ", PasswordHash=%s"
            args.append(hash_pw(f["Password"]))
        if write(sql + " WHERE LibrarianID=%s", args + [lid], "Librarian updated."):
            return redirect(url_for("librarians"))
    return render_template("form.html", title=f"Edit librarian: {lb['FullName']}", fields=librarian_fields(lb),
                           cancel=url_for("librarians"), submit="Save changes")


@app.route("/librarians/<int:lid>/delete", methods=["POST"])
@login_required("librarian")
def librarian_delete(lid):
    if lid == session["uid"]:
        flash("You cannot delete the account you are signed in with.", "error")
    else:
        write("DELETE FROM LIBRARIAN WHERE LibrarianID=%s", (lid,), "Librarian deleted.")
    return redirect(url_for("librarians"))


# ----------------------------- Loans (FR3, FR4, FR6) ----------------------
@app.route("/loans")
@login_required("librarian")
def loans():
    flt = request.args.get("filter", "open")
    where = {"open": "l.ReturnDate IS NULL",
             "overdue": "l.ReturnDate IS NULL AND l.DueDate < CURDATE()",
             "returned": "l.ReturnDate IS NOT NULL",
             "all": "1=1"}.get(flt, "l.ReturnDate IS NULL")
    rows = db.query_all(f"""
        SELECT l.LoanID, s.FullName AS Student, b.Title, bc.ShelfLocation, lb.FullName AS IssuedBy,
               l.LoanDate, l.DueDate, l.ReturnDate, f.Amount AS Fine, f.PaidStatus,
               CASE WHEN l.ReturnDate IS NULL AND l.DueDate < CURDATE()
                    THEN DATEDIFF(CURDATE(), l.DueDate) ELSE 0 END AS DaysOverdue
        FROM LOAN l
        JOIN STUDENT s   ON s.StudentID = l.StudentID
        JOIN BOOK_COPY bc ON bc.CopyID = l.CopyID
        JOIN BOOK b       ON b.BookID = bc.BookID
        JOIN LIBRARIAN lb ON lb.LibrarianID = l.LibrarianID
        LEFT JOIN FINE f  ON f.LoanID = l.LoanID
        WHERE {where} ORDER BY l.LoanDate DESC, l.LoanID DESC""")
    return render_template("loans.html", loans=rows, flt=flt)


@app.route("/loans/new", methods=["GET", "POST"])
@login_required("librarian")
def loan_new():
    if request.method == "POST":
        if write("INSERT INTO LOAN (StudentID, CopyID, LibrarianID) VALUES (%s,%s,%s)",
                 (int(request.form["StudentID"]), int(request.form["CopyID"]), session["uid"]),
                 "Loan recorded. Due date is 14 days from today."):
            return redirect(url_for("loans"))
    studs = db.query_all("SELECT StudentID, FullName FROM STUDENT ORDER BY FullName")
    copies = db.query_all("""SELECT bc.CopyID, b.Title, bc.ShelfLocation FROM BOOK_COPY bc
                             JOIN BOOK b ON b.BookID = bc.BookID WHERE bc.Status='Available'
                             ORDER BY b.Title, bc.CopyID""")
    fields = [
        dict(name="StudentID", label="Student", type="select", required=True,
             options=[(s["StudentID"], f"{s['FullName']} ({s['StudentID']})") for s in studs]),
        dict(name="CopyID", label="Available copy", type="select", required=True,
             options=[(c["CopyID"], f"{c['Title']} - {c['ShelfLocation'] or 'no shelf'} (copy {c['CopyID']})")
                      for c in copies],
             help="Only copies whose status is Available are listed (FR4)."),
    ]
    return render_template("form.html", title="Lend a book", fields=fields, cancel=url_for("loans"),
                           submit="Record loan")


@app.route("/loans/<int:loan_id>/return", methods=["POST"])
@login_required("librarian")
def loan_return(loan_id):
    try:
        _, n = db.execute("UPDATE LOAN SET ReturnDate = CURDATE() WHERE LoanID=%s AND ReturnDate IS NULL",
                          (loan_id,))
        if not n:
            flash("That loan is already returned.", "error")
        else:
            fine = db.query_one("SELECT Amount FROM FINE WHERE LoanID=%s", (loan_id,))
            flash(f"Returned late - a fine of {fine['Amount']} SAR was created automatically."
                  if fine else "Book returned on time. The copy is available again.", "ok")
    except pymysql.MySQLError as err:
        flash(friendly(err), "error")
    return redirect(request.referrer or url_for("loans"))


@app.route("/loans/<int:loan_id>/renew", methods=["POST"])
@login_required("librarian")
def loan_renew(loan_id):
    _, n = db.execute("UPDATE LOAN SET DueDate = DATE_ADD(DueDate, INTERVAL 14 DAY) "
                      "WHERE LoanID=%s AND ReturnDate IS NULL AND DueDate >= CURDATE()", (loan_id,))
    flash("Due date extended by 14 days." if n else "Only open loans that are not overdue can be renewed.",
          "ok" if n else "error")
    return redirect(request.referrer or url_for("loans"))


@app.route("/loans/<int:loan_id>/delete", methods=["POST"])
@login_required("librarian")
def loan_delete(loan_id):
    write("DELETE FROM LOAN WHERE LoanID=%s", (loan_id,), "Loan record deleted.")
    return redirect(request.referrer or url_for("loans"))


# --------------------------- Reservations (FR5) ---------------------------
@app.route("/reservations")
@login_required("librarian")
def reservations():
    rows = db.query_all("""
        SELECT r.ReservationID, s.FullName AS Student, b.Title, r.ReservationDate, r.Status,
               v.AvailableCopies
        FROM RESERVATION r
        JOIN STUDENT s ON s.StudentID = r.StudentID
        JOIN BOOK b    ON b.BookID = r.BookID
        JOIN v_available_books v ON v.BookID = b.BookID
        ORDER BY FIELD(r.Status,'Active','Fulfilled','Cancelled'), r.ReservationDate, r.ReservationID""")
    return render_template("reservations.html", reservations=rows, statuses=RES_STATUSES)


@app.route("/reservations/<int:rid>/status", methods=["POST"])
@login_required("librarian")
def reservation_status(rid):
    new = request.form.get("Status")
    if new in RES_STATUSES:
        write("UPDATE RESERVATION SET Status=%s WHERE ReservationID=%s", (new, rid), "Reservation updated.")
    return redirect(url_for("reservations"))


@app.route("/reservations/<int:rid>/delete", methods=["POST"])
@login_required("librarian")
def reservation_delete(rid):
    write("DELETE FROM RESERVATION WHERE ReservationID=%s", (rid,), "Reservation deleted.")
    return redirect(url_for("reservations"))


# ------------------------------ Fines (FR6, FR8) --------------------------
@app.route("/fines")
@login_required("librarian")
def fines():
    flt = request.args.get("filter", "unpaid")
    where = {"unpaid": "f.PaidStatus='Unpaid'", "paid": "f.PaidStatus='Paid'", "all": "1=1"}.get(flt, "1=1")
    rows = db.query_all(f"""
        SELECT f.FineID, f.LoanID, s.FullName AS Student, b.Title, f.Amount, f.IssueDate, f.PaidStatus
        FROM FINE f JOIN LOAN l ON l.LoanID=f.LoanID JOIN STUDENT s ON s.StudentID=l.StudentID
        JOIN BOOK_COPY bc ON bc.CopyID=l.CopyID JOIN BOOK b ON b.BookID=bc.BookID
        WHERE {where} ORDER BY f.IssueDate DESC, f.FineID DESC""")
    total = sum(r["Amount"] for r in rows)
    return render_template("fines.html", fines=rows, flt=flt, total=total)


@app.route("/fines/new", methods=["GET", "POST"])
@login_required("librarian")
def fine_new():
    if request.method == "POST":
        f = request.form
        if write("INSERT INTO FINE (LoanID, Amount, IssueDate) VALUES (%s,%s,CURDATE())",
                 (int(f["LoanID"]), f["Amount"]), "Fine recorded."):
            return redirect(url_for("fines"))
    loans_ = db.query_all("""SELECT l.LoanID, s.FullName, b.Title FROM LOAN l
        JOIN STUDENT s ON s.StudentID=l.StudentID JOIN BOOK_COPY bc ON bc.CopyID=l.CopyID
        JOIN BOOK b ON b.BookID=bc.BookID
        WHERE l.LoanID NOT IN (SELECT LoanID FROM FINE) ORDER BY l.LoanID DESC""")
    fields = [
        dict(name="LoanID", label="Loan", type="select", required=True,
             options=[(r["LoanID"], f"#{r['LoanID']} - {r['FullName']} - {r['Title']}") for r in loans_],
             help="A loan can have only one fine. Late returns get theirs automatically."),
        dict(name="Amount", label="Amount (SAR)", type="number", required=True, step="0.01", min=0),
    ]
    return render_template("form.html", title="Add a manual fine", fields=fields, cancel=url_for("fines"),
                           submit="Add fine")


@app.route("/fines/<int:fid>/paid", methods=["POST"])
@login_required("librarian")
def fine_paid(fid):
    new = "Paid" if request.form.get("Status") == "Paid" else "Unpaid"
    write("UPDATE FINE SET PaidStatus=%s WHERE FineID=%s", (new, fid), f"Fine marked {new.lower()}.")
    return redirect(request.referrer or url_for("fines"))


@app.route("/fines/<int:fid>/delete", methods=["POST"])
@login_required("librarian")
def fine_delete(fid):
    write("DELETE FROM FINE WHERE FineID=%s", (fid,), "Fine deleted.")
    return redirect(url_for("fines"))


# ------------------------------ Reports (FR8) -----------------------------
@app.route("/reports")
@login_required("librarian")
def reports():
    return render_template(
        "reports.html",
        overdue=db.query_all("SELECT * FROM v_overdue_loans ORDER BY DaysOverdue DESC"),
        popular=db.query_all("SELECT * FROM v_most_borrowed_books LIMIT 10"),
        unpaid=db.query_all("SELECT * FROM v_unpaid_fines ORDER BY Amount DESC"),
        by_category=db.query_all("""
            SELECT c.CategoryName, COUNT(l.LoanID) AS Loans
            FROM CATEGORY c LEFT JOIN BOOK b ON b.CategoryID=c.CategoryID
            LEFT JOIN BOOK_COPY bc ON bc.BookID=b.BookID LEFT JOIN LOAN l ON l.CopyID=bc.CopyID
            GROUP BY c.CategoryID, c.CategoryName ORDER BY Loans DESC, c.CategoryName"""),
    )


# ==========================================================================
# STUDENT AREA
# ==========================================================================
@app.route("/catalog")
@login_required("student")
def catalog():
    a = page_args("q", "category")
    sql, args = "SELECT * FROM v_available_books WHERE 1=1", []
    if a["q"]:
        sql += " AND (Title LIKE %s OR Author LIKE %s)"
        args += [f"%{a['q']}%"] * 2
    if a["category"]:
        sql += " AND CategoryID = %s"
        args.append(a["category"])
    rows = db.query_all(sql + " ORDER BY Title", args)
    mine = {r["BookID"] for r in db.query_all(
        "SELECT BookID FROM RESERVATION WHERE StudentID=%s AND Status='Active'", (session["uid"],))}
    cats = db.query_all("SELECT CategoryID, CategoryName FROM CATEGORY ORDER BY CategoryName")
    return render_template("catalog.html", books=rows, cats=cats, a=a, reserved=mine)


@app.route("/reserve/<int:book_id>", methods=["POST"])
@login_required("student")
def reserve(book_id):
    write("INSERT INTO RESERVATION (StudentID, BookID) VALUES (%s,%s)", (session["uid"], book_id),
          "Reservation placed. The library will keep the next returned copy for you.")
    return redirect(url_for("my_reservations"))


@app.route("/my/loans")
@login_required("student")
def my_loans():
    rows = db.query_all("""
        SELECT l.LoanID, b.Title, bc.ShelfLocation, l.LoanDate, l.DueDate, l.ReturnDate,
               CASE WHEN l.ReturnDate IS NULL AND l.DueDate < CURDATE()
                    THEN DATEDIFF(CURDATE(), l.DueDate) ELSE 0 END AS DaysOverdue
        FROM LOAN l JOIN BOOK_COPY bc ON bc.CopyID=l.CopyID JOIN BOOK b ON b.BookID=bc.BookID
        WHERE l.StudentID=%s ORDER BY (l.ReturnDate IS NOT NULL), l.DueDate""", (session["uid"],))
    return render_template("my_loans.html", loans=rows)


@app.route("/my/reservations")
@login_required("student")
def my_reservations():
    rows = db.query_all("""
        SELECT r.ReservationID, b.Title, r.ReservationDate, r.Status, v.AvailableCopies
        FROM RESERVATION r JOIN BOOK b ON b.BookID=r.BookID JOIN v_available_books v ON v.BookID=b.BookID
        WHERE r.StudentID=%s ORDER BY FIELD(r.Status,'Active','Fulfilled','Cancelled'), r.ReservationDate DESC""",
        (session["uid"],))
    return render_template("my_reservations.html", reservations=rows)


@app.route("/my/reservations/<int:rid>/cancel", methods=["POST"])
@login_required("student")
def my_reservation_cancel(rid):
    _, n = db.execute("UPDATE RESERVATION SET Status='Cancelled' "
                      "WHERE ReservationID=%s AND StudentID=%s AND Status='Active'", (rid, session["uid"]))
    flash("Reservation cancelled." if n else "That reservation cannot be cancelled.", "ok" if n else "error")
    return redirect(url_for("my_reservations"))


@app.route("/my/fines")
@login_required("student")
def my_fines():
    rows = db.query_all("""
        SELECT f.FineID, b.Title, f.Amount, f.IssueDate, f.PaidStatus
        FROM FINE f JOIN LOAN l ON l.LoanID=f.LoanID JOIN BOOK_COPY bc ON bc.CopyID=l.CopyID
        JOIN BOOK b ON b.BookID=bc.BookID WHERE l.StudentID=%s ORDER BY f.IssueDate DESC""", (session["uid"],))
    due = sum(r["Amount"] for r in rows if r["PaidStatus"] == "Unpaid")
    return render_template("my_fines.html", fines=rows, due=due)


@app.route("/my/profile", methods=["GET", "POST"])
@login_required("student")
def my_profile():
    s = db.query_one("SELECT * FROM STUDENT WHERE StudentID=%s", (session["uid"],))
    if request.method == "POST":
        f = request.form
        sql, args = "UPDATE STUDENT SET Email=%s, Phone=%s", [f["Email"].strip(), f.get("Phone", "").strip() or None]
        if f.get("Password"):
            sql += ", PasswordHash=%s"
            args.append(hash_pw(f["Password"]))
        if write(sql + " WHERE StudentID=%s", args + [session["uid"]], "Your details were updated."):
            return redirect(url_for("my_profile"))
    fields = [
        dict(name="FullName", label="Full name", value=s["FullName"], readonly=True),
        dict(name="Email", label="Email", type="email", value=s["Email"], required=True, maxlength=100),
        dict(name="Phone", label="Phone", value=s["Phone"] or "", maxlength=20),
        dict(name="Password", label="New password (leave empty to keep)", type="password"),
    ]
    return render_template("form.html", title="My details", fields=fields, cancel=url_for("catalog"),
                           submit="Save changes")


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000, debug=False)
