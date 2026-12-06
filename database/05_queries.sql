-- =====================================================================
-- 05_queries.sql : query development (Deliverable 3, part B)
-- For every table: 3 basic queries + 2 aggregate queries (= 5 per table).
-- Then: joins, views, GROUP BY / HAVING, sub-queries and set operations.
-- Every query is labelled  "-- Q: <id> | <purpose>"  and can be run alone.
-- Note: INTERSECT / EXCEPT need MySQL 8.0.31+ or MariaDB 10.3+.
-- =====================================================================
USE university_library;

-- ############################ CATEGORY ################################
-- Q: CAT-B1 | LIKE, OR, ALIAS, ORDER BY: categories about studies or literature
SELECT CategoryID AS ID, CategoryName AS Category, Description
FROM   CATEGORY
WHERE  CategoryName LIKE '%Studies%' OR CategoryName LIKE '%Literature%'
ORDER BY CategoryName;

-- Q: CAT-B2 | DISTINCT, IN (sub-query): categories that have a book published in 2015 or later
SELECT DISTINCT c.CategoryName
FROM   CATEGORY c
WHERE  c.CategoryID IN (SELECT CategoryID FROM BOOK WHERE PublishYear >= 2015)
ORDER BY c.CategoryName;

-- Q: CAT-B3 | NOT IN: categories with no book published before 2000
SELECT CategoryName
FROM   CATEGORY
WHERE  CategoryID NOT IN (SELECT CategoryID FROM BOOK WHERE PublishYear < 2000)
ORDER BY CategoryName;

-- Q: CAT-A1 | COUNT, MIN, MAX, LEFT JOIN, GROUP BY: titles and year range per category
SELECT c.CategoryName, COUNT(b.BookID) AS Titles,
       MIN(b.PublishYear) AS Oldest, MAX(b.PublishYear) AS Newest
FROM   CATEGORY c
LEFT JOIN BOOK b ON b.CategoryID = c.CategoryID
GROUP BY c.CategoryID, c.CategoryName
ORDER BY Titles DESC, c.CategoryName;

-- Q: CAT-A2 | AVG, COUNT, GROUP BY, HAVING: categories with at least 3 titles
SELECT c.CategoryName, COUNT(*) AS Titles, ROUND(AVG(b.PublishYear)) AS AvgPublishYear
FROM   CATEGORY c
JOIN   BOOK b ON b.CategoryID = c.CategoryID
GROUP BY c.CategoryID, c.CategoryName
HAVING COUNT(*) >= 3;

-- ############################# BOOK ###################################
-- Q: BOOK-B1 | BETWEEN, ORDER BY: books published 2015-2020, newest first
SELECT Title, Author, PublishYear
FROM   BOOK
WHERE  PublishYear BETWEEN 2015 AND 2020
ORDER BY PublishYear DESC, Title;

-- Q: BOOK-B2 | LIKE, OR, AND: database or algorithm books published after 2008
SELECT BookID, Title, Author
FROM   BOOK
WHERE  (Title LIKE '%Database%' OR Title LIKE '%Algorithms%') AND PublishYear > 2008;

-- Q: BOOK-B3 | arithmetic, ALIAS, IN: age in years of Pearson / McGraw-Hill books
SELECT Title, Publisher, YEAR(CURDATE()) - PublishYear AS AgeInYears
FROM   BOOK
WHERE  Publisher IN ('Pearson', 'McGraw-Hill')
ORDER BY AgeInYears DESC, Title;

-- Q: BOOK-A1 | COUNT, MIN, MAX, AVG: summary of the whole catalogue
SELECT COUNT(*) AS TotalTitles, MIN(PublishYear) AS Oldest, MAX(PublishYear) AS Newest,
       ROUND(AVG(PublishYear), 1) AS AvgYear
FROM   BOOK;

-- Q: BOOK-A2 | COUNT, GROUP BY, HAVING: publishers with 2 or more titles
SELECT Publisher, COUNT(*) AS Titles
FROM   BOOK
GROUP BY Publisher
HAVING COUNT(*) >= 2
ORDER BY Titles DESC, Publisher;

-- ########################### BOOK_COPY ################################
-- Q: COPY-B1 | WHERE, ORDER BY: copies that are currently borrowed
SELECT CopyID, BookID, ShelfLocation, Status
FROM   BOOK_COPY
WHERE  Status = 'Borrowed'
ORDER BY ShelfLocation;

-- Q: COPY-B2 | INNER JOIN, IN: borrowed or lost copies with their titles
SELECT bc.CopyID, b.Title, bc.ShelfLocation, bc.Status
FROM   BOOK_COPY bc
JOIN   BOOK b ON b.BookID = bc.BookID
WHERE  bc.Status IN ('Borrowed', 'Lost')
ORDER BY b.Title, bc.CopyID;

-- Q: COPY-B3 | LIKE, AND NOT: available Computer Science copies (shelf code CS-)
SELECT CopyID, ShelfLocation, Status
FROM   BOOK_COPY
WHERE  ShelfLocation LIKE 'CS-%' AND NOT Status = 'Borrowed' AND Status <> 'Lost'
ORDER BY ShelfLocation;

-- Q: COPY-A1 | COUNT, GROUP BY: number of copies per status
SELECT Status, COUNT(*) AS Copies
FROM   BOOK_COPY
GROUP BY Status
ORDER BY Copies DESC;

-- Q: COPY-A2 | COUNT, SUM, GROUP BY, HAVING: titles that have no available copy
SELECT b.Title, COUNT(bc.CopyID) AS TotalCopies, SUM(bc.Status = 'Available') AS AvailableCopies
FROM   BOOK b
JOIN   BOOK_COPY bc ON bc.BookID = b.BookID
GROUP BY b.BookID, b.Title
HAVING SUM(bc.Status = 'Available') = 0
ORDER BY b.Title;

-- ############################ STUDENT #################################
-- Q: STU-B1 | BETWEEN, ORDER BY: students with IDs 4410101 to 4410105
SELECT StudentID, FullName, Email
FROM   STUDENT
WHERE  StudentID BETWEEN 441-0101 AND 441-0105
ORDER BY FullName;

-- Q: STU-B2 | LIKE, OR, IS NOT NULL: students from two families who have a phone number
SELECT FullName, Username, Phone
FROM   STUDENT
WHERE  (FullName LIKE '%Al-Harbi' OR FullName LIKE '%Al-Otaibi') AND Phone IS NOT NULL
ORDER BY Username;

-- Q: STU-B3 | DISTINCT, IN (sub-query), IS NULL: students who currently hold a book
SELECT DISTINCT s.StudentID, s.FullName
FROM   STUDENT s
WHERE  s.StudentID IN (SELECT StudentID FROM LOAN WHERE ReturnDate IS NULL)
ORDER BY s.FullName;

-- Q: STU-A1 | COUNT, MIN, MAX: size of the membership
SELECT COUNT(*) AS Students, MIN(StudentID) AS FirstID, MAX(StudentID) AS LastID
FROM   STUDENT;

-- Q: STU-A2 | COUNT, LEFT JOIN, GROUP BY: total loans per student (including zero)
SELECT s.FullName, COUNT(l.LoanID) AS TotalLoans
FROM   STUDENT s
LEFT JOIN LOAN l ON l.StudentID = s.StudentID
GROUP BY s.StudentID, s.FullName
ORDER BY TotalLoans DESC, s.FullName;

-- ########################### LIBRARIAN ################################
-- Q: LIB-B1 | ORDER BY: all librarians
SELECT LibrarianID, FullName, Email
FROM   LIBRARIAN
ORDER BY FullName;

-- Q: LIB-B2 | LIKE, OR: librarians whose username starts with m or l
SELECT FullName, Username
FROM   LIBRARIAN
WHERE  Username LIKE 'm%' OR Username LIKE 'l%';

-- Q: LIB-B3 | NOT IN: librarians who issued no loan on or after 2 Dec 2026
SELECT FullName
FROM   LIBRARIAN
WHERE  LibrarianID NOT IN (SELECT LibrarianID FROM LOAN WHERE LoanDate >= '2026-12-02');

-- Q: LIB-A1 | COUNT, JOIN, GROUP BY: loans issued by each librarian
SELECT lb.FullName, COUNT(*) AS LoansIssued
FROM   LIBRARIAN lb
JOIN   LOAN l ON l.LibrarianID = lb.LibrarianID
GROUP BY lb.LibrarianID, lb.FullName
ORDER BY LoansIssued DESC;

-- Q: LIB-A2 | MIN, MAX, GROUP BY, HAVING: first and last loan date per librarian
SELECT lb.FullName, MIN(l.LoanDate) AS FirstLoan, MAX(l.LoanDate) AS LastLoan
FROM   LIBRARIAN lb
JOIN   LOAN l ON l.LibrarianID = lb.LibrarianID
GROUP BY lb.LibrarianID, lb.FullName
HAVING COUNT(*) > 5;

-- ############################## LOAN ##################################
-- Q: LOAN-B1 | IS NULL, AND, ORDER BY: overdue open loans
SELECT LoanID, StudentID, CopyID, LoanDate, DueDate
FROM   LOAN
WHERE  ReturnDate IS NULL AND DueDate < CURDATE()
ORDER BY DueDate;

-- Q: LOAN-B2 | arithmetic (DATEDIFF), ALIAS: loans returned late and by how many days
SELECT LoanID, DueDate, ReturnDate, DATEDIFF(ReturnDate, DueDate) AS DaysLate
FROM   LOAN
WHERE  ReturnDate > DueDate
ORDER BY DaysLate DESC;

-- Q: LOAN-B3 | BETWEEN, AND NOT: October loans not issued by librarian 1
SELECT LoanID, LoanDate, LibrarianID
FROM   LOAN
WHERE  LoanDate BETWEEN '2026-10-01' AND '2026-10-31' AND NOT LibrarianID = 1
ORDER BY LoanDate;

-- Q: LOAN-A1 | COUNT, SUM, AVG, MAX: loan statistics
SELECT COUNT(*) AS TotalLoans,
       SUM(ReturnDate IS NULL) AS OpenLoans,
       ROUND(AVG(DATEDIFF(ReturnDate, LoanDate)), 1) AS AvgDaysKept,
       MAX(DATEDIFF(ReturnDate, DueDate)) AS WorstDelay
FROM   LOAN;

-- Q: LOAN-A2 | COUNT, GROUP BY: number of loans per month
SELECT DATE_FORMAT(LoanDate, '%Y-%m') AS LoanMonth, COUNT(*) AS Loans
FROM   LOAN
GROUP BY DATE_FORMAT(LoanDate, '%Y-%m')
ORDER BY LoanMonth;

-- ########################## RESERVATION ###############################
-- Q: RES-B1 | WHERE, ORDER BY: active reservations, oldest first
SELECT ReservationID, StudentID, BookID, ReservationDate
FROM   RESERVATION
WHERE  Status = 'Active'
ORDER BY ReservationDate;

-- Q: RES-B2 | IN, BETWEEN, AND: closed reservations placed in Oct-Nov 2026
SELECT ReservationID, StudentID, BookID, ReservationDate, Status
FROM   RESERVATION
WHERE  Status IN ('Fulfilled', 'Cancelled')
  AND  ReservationDate BETWEEN '2026-10-01' AND '2026-11-30';

-- Q: RES-B3 | DISTINCT, <>: books that were reserved and not cancelled
SELECT DISTINCT BookID
FROM   RESERVATION
WHERE  Status <> 'Cancelled'
ORDER BY BookID;

-- Q: RES-A1 | COUNT, GROUP BY: reservations per status
SELECT Status, COUNT(*) AS Reservations
FROM   RESERVATION
GROUP BY Status;

-- Q: RES-A2 | COUNT, MIN, JOIN, GROUP BY, HAVING: books with 2+ active reservations
SELECT b.Title, COUNT(*) AS ActiveReservations, MIN(r.ReservationDate) AS OldestRequest
FROM   RESERVATION r
JOIN   BOOK b ON b.BookID = r.BookID
WHERE  r.Status = 'Active'
GROUP BY b.BookID, b.Title
HAVING COUNT(*) >= 2;

-- ############################## FINE ##################################
-- Q: FINE-B1 | WHERE, ORDER BY: unpaid fines, largest first
SELECT FineID, LoanID, Amount, IssueDate
FROM   FINE
WHERE  PaidStatus = 'Unpaid'
ORDER BY Amount DESC;

-- Q: FINE-B2 | arithmetic, BETWEEN, IN: fines of 4-10 SAR converted to USD (peg 3.75)
SELECT FineID, Amount AS AmountSAR, ROUND(Amount / 3.75, 2) AS AmountUSD
FROM   FINE
WHERE  Amount BETWEEN 4 AND 10 AND PaidStatus IN ('Unpaid', 'Paid')
ORDER BY Amount;

-- Q: FINE-B3 | OR: fines issued from 25 Oct 2026 or of at least 9 SAR
SELECT FineID, LoanID, Amount, IssueDate
FROM   FINE
WHERE  IssueDate >= '2026-10-25' OR Amount >= 9
ORDER BY FineID;

-- Q: FINE-A1 | COUNT, SUM, AVG, MAX: fine statistics
SELECT COUNT(*) AS Fines, SUM(Amount) AS TotalSAR, ROUND(AVG(Amount), 2) AS AvgSAR, MAX(Amount) AS MaxSAR
FROM   FINE;

-- Q: FINE-A2 | COUNT, SUM, GROUP BY: paid versus unpaid fines
SELECT PaidStatus, COUNT(*) AS Fines, SUM(Amount) AS TotalSAR
FROM   FINE
GROUP BY PaidStatus;

-- ############################## JOINS #################################
-- Q: JOIN-1 | INNER JOIN (5 tables): every loan with student, title and librarian
SELECT l.LoanID, s.FullName AS Student, b.Title, lb.FullName AS IssuedBy,
       l.LoanDate, l.DueDate, l.ReturnDate
FROM   LOAN l
INNER JOIN STUDENT   s  ON s.StudentID    = l.StudentID
INNER JOIN BOOK_COPY bc ON bc.CopyID      = l.CopyID
INNER JOIN BOOK      b  ON b.BookID       = bc.BookID
INNER JOIN LIBRARIAN lb ON lb.LibrarianID = l.LibrarianID
ORDER BY l.LoanID
LIMIT 10;

-- Q: JOIN-2 | LEFT OUTER JOIN: all titles with times borrowed, never-borrowed ones show 0
SELECT b.Title, COUNT(l.LoanID) AS TimesBorrowed
FROM   BOOK b
LEFT JOIN BOOK_COPY bc ON bc.BookID = b.BookID
LEFT JOIN LOAN l       ON l.CopyID  = bc.CopyID
GROUP BY b.BookID, b.Title
ORDER BY TimesBorrowed ASC, b.Title
LIMIT 8;

-- Q: JOIN-3 | RIGHT OUTER JOIN: all returned loans, with the fine if there is one
SELECT l.LoanID, l.DueDate, l.ReturnDate, f.FineID, f.Amount
FROM   FINE f
RIGHT JOIN LOAN l ON l.LoanID = f.LoanID
WHERE  l.ReturnDate IS NOT NULL
ORDER BY f.Amount DESC, l.LoanID
LIMIT 10;

-- Q: JOIN-4 | FULL OUTER JOIN (LEFT UNION RIGHT): students versus active reservations
SELECT s.FullName, r.ReservationID, r.Status
FROM   STUDENT s LEFT JOIN RESERVATION r ON r.StudentID = s.StudentID AND r.Status = 'Active'
UNION
SELECT s.FullName, r.ReservationID, r.Status
FROM   STUDENT s RIGHT JOIN RESERVATION r ON r.StudentID = s.StudentID AND r.Status = 'Active'
ORDER BY ReservationID DESC, FullName
LIMIT 8;

-- Q: JOIN-5 | SELF JOIN: pairs of titles from the same publisher and category
SELECT b1.Title AS Title1, b2.Title AS Title2, b1.Publisher
FROM   BOOK b1
JOIN   BOOK b2 ON b1.Publisher = b2.Publisher AND b1.CategoryID = b2.CategoryID
              AND b1.BookID < b2.BookID
ORDER BY b1.Publisher, b1.Title
LIMIT 8;

-- ############################ GROUP BY / HAVING #######################
-- Q: GRP-1 | GROUP BY + HAVING: students who borrowed 3 or more times
SELECT s.FullName, COUNT(*) AS Loans
FROM   LOAN l
JOIN   STUDENT s ON s.StudentID = l.StudentID
GROUP BY s.StudentID, s.FullName
HAVING COUNT(*) >= 3
ORDER BY Loans DESC, s.FullName;

-- Q: GRP-2 | GROUP BY + HAVING: categories whose fines exceed 5 SAR in total
SELECT c.CategoryName, SUM(f.Amount) AS TotalFines
FROM   FINE f
JOIN   LOAN l       ON l.LoanID  = f.LoanID
JOIN   BOOK_COPY bc ON bc.CopyID = l.CopyID
JOIN   BOOK b       ON b.BookID  = bc.BookID
JOIN   CATEGORY c   ON c.CategoryID = b.CategoryID
GROUP BY c.CategoryID, c.CategoryName
HAVING SUM(f.Amount) > 5
ORDER BY TotalFines DESC;

-- ############################ SUB-QUERIES #############################
-- Q: SUB-1 | NOT EXISTS: titles that were never borrowed
SELECT b.Title
FROM   BOOK b
WHERE  NOT EXISTS (SELECT 1 FROM BOOK_COPY bc JOIN LOAN l ON l.CopyID = bc.CopyID
                   WHERE bc.BookID = b.BookID)
ORDER BY b.Title;

-- Q: SUB-2 | scalar sub-query: fines larger than the average fine
SELECT FineID, LoanID, Amount
FROM   FINE
WHERE  Amount > (SELECT AVG(Amount) FROM FINE)
ORDER BY Amount DESC;

-- ############################ SET OPERATIONS ##########################
-- Q: SET-1 | UNION: students with an open loan OR an active reservation
SELECT StudentID FROM LOAN WHERE ReturnDate IS NULL
UNION
SELECT StudentID FROM RESERVATION WHERE Status = 'Active'
ORDER BY StudentID;

-- Q: SET-2 | INTERSECT: students with an open loan AND an active reservation
SELECT StudentID FROM LOAN WHERE ReturnDate IS NULL
INTERSECT
SELECT StudentID FROM RESERVATION WHERE Status = 'Active'
ORDER BY StudentID;

-- Q: SET-3 | EXCEPT: students with an open loan but NO active reservation
SELECT StudentID FROM LOAN WHERE ReturnDate IS NULL
EXCEPT
SELECT StudentID FROM RESERVATION WHERE Status = 'Active'
ORDER BY StudentID;

-- ############################### VIEWS ################################
-- Q: VIEW-1 | v_available_books: titles with no available copy
SELECT Title, TotalCopies, AvailableCopies FROM v_available_books WHERE AvailableCopies = 0 ORDER BY Title;

-- Q: VIEW-2 | v_overdue_loans: overdue report (FR8)
SELECT LoanID, StudentName, Title, DueDate, DaysOverdue, EstimatedFine FROM v_overdue_loans ORDER BY DaysOverdue DESC;

-- Q: VIEW-3 | v_unpaid_fines: unpaid fines report (FR8)
SELECT FineID, StudentName, Title, Amount, IssueDate FROM v_unpaid_fines ORDER BY Amount DESC;

-- Q: VIEW-4 | v_most_borrowed_books: top 5 most borrowed titles (FR8)
SELECT Title, TimesBorrowed FROM v_most_borrowed_books LIMIT 5;

-- Q: VIEW-5 | v_student_summary: students with unpaid fines
SELECT FullName, TotalLoans, OpenLoans, UnpaidFines FROM v_student_summary WHERE UnpaidFines > 0 ORDER BY UnpaidFines DESC;
