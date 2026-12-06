-- =====================================================================
-- 04_views.sql : views for daily library work and the FR8 reports
-- Run after 03_sample_data.sql.
-- =====================================================================
USE university_library;

-- (1) Catalogue with availability per title (FR1, FR4)
CREATE OR REPLACE VIEW v_available_books AS
SELECT  b.BookID, b.ISBN, b.Title, b.Author, b.Publisher, b.PublishYear,
        c.CategoryID, c.CategoryName,
        COUNT(bc.CopyID)                     AS TotalCopies,
        COALESCE(SUM(bc.Status = 'Available'), 0) AS AvailableCopies
FROM    BOOK b
JOIN    CATEGORY c       ON c.CategoryID = b.CategoryID
LEFT JOIN BOOK_COPY bc   ON bc.BookID    = b.BookID
GROUP BY b.BookID, b.ISBN, b.Title, b.Author, b.Publisher, b.PublishYear,
         c.CategoryID, c.CategoryName;

-- (2) All loans that are still open, with who/what/when (FR3)
CREATE OR REPLACE VIEW v_active_loans AS
SELECT  l.LoanID, s.StudentID, s.FullName AS StudentName,
        bc.CopyID, b.Title, bc.ShelfLocation,
        lb.FullName AS IssuedBy, l.LoanDate, l.DueDate,
        GREATEST(DATEDIFF(CURDATE(), l.DueDate), 0) AS DaysOverdue
FROM    LOAN l
JOIN    STUDENT   s  ON s.StudentID   = l.StudentID
JOIN    BOOK_COPY bc ON bc.CopyID     = l.CopyID
JOIN    BOOK      b  ON b.BookID      = bc.BookID
JOIN    LIBRARIAN lb ON lb.LibrarianID = l.LibrarianID
WHERE   l.ReturnDate IS NULL;

-- (3) Overdue report with the fine the student would pay today (FR6, FR8)
CREATE OR REPLACE VIEW v_overdue_loans AS
SELECT  LoanID, StudentID, StudentName, Title, DueDate, DaysOverdue,
        DaysOverdue * 1.00 AS EstimatedFine
FROM    v_active_loans
WHERE   DaysOverdue > 0;

-- (4) Unpaid fines with student and book (FR8)
CREATE OR REPLACE VIEW v_unpaid_fines AS
SELECT  f.FineID, f.LoanID, s.StudentID, s.FullName AS StudentName,
        b.Title, f.Amount, f.IssueDate
FROM    FINE f
JOIN    LOAN l       ON l.LoanID  = f.LoanID
JOIN    STUDENT s    ON s.StudentID = l.StudentID
JOIN    BOOK_COPY bc ON bc.CopyID = l.CopyID
JOIN    BOOK b       ON b.BookID  = bc.BookID
WHERE   f.PaidStatus = 'Unpaid';

-- (5) Most borrowed books (FR8)
CREATE OR REPLACE VIEW v_most_borrowed_books AS
SELECT  b.BookID, b.Title, b.Author, COUNT(l.LoanID) AS TimesBorrowed
FROM    BOOK b
JOIN    BOOK_COPY bc ON bc.BookID = b.BookID
JOIN    LOAN l       ON l.CopyID  = bc.CopyID
GROUP BY b.BookID, b.Title, b.Author
ORDER BY TimesBorrowed DESC, b.Title;

-- (6) One line per student: loans, open loans, unpaid fines (librarian overview)
CREATE OR REPLACE VIEW v_student_summary AS
SELECT  s.StudentID, s.FullName,
        COUNT(DISTINCT l.LoanID)                          AS TotalLoans,
        COUNT(DISTINCT CASE WHEN l.ReturnDate IS NULL THEN l.LoanID END) AS OpenLoans,
        COALESCE(SUM(CASE WHEN f.PaidStatus = 'Unpaid' THEN f.Amount END), 0) AS UnpaidFines
FROM    STUDENT s
LEFT JOIN LOAN l ON l.StudentID = s.StudentID
LEFT JOIN FINE f ON f.LoanID    = l.LoanID
GROUP BY s.StudentID, s.FullName;
