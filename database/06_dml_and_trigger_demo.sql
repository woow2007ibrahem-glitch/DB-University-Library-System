-- =====================================================================
-- 06_dml_and_trigger_demo.sql : INSERT / UPDATE / DELETE examples and
-- trigger demonstrations. Everything runs inside a transaction that is
-- ROLLED BACK at the end, so the sample data stays unchanged.
-- Statements marked "EXPECTED ERROR" are rejected on purpose; run them one
-- by one (or use  mysql --force < 06_dml_and_trigger_demo.sql).
-- =====================================================================
USE university_library;
START TRANSACTION;

-- ---- INSERT / UPDATE / DELETE (FR1, FR2) ----
INSERT INTO CATEGORY (CategoryName, Description) VALUES ('History', 'World and regional history');
INSERT INTO BOOK (ISBN, Title, Author, Publisher, PublishYear, CategoryID)
VALUES ('978-0000000001', 'A Short History of Arabia', 'Sample Author', 'Sample Press', 2020,
        (SELECT CategoryID FROM CATEGORY WHERE CategoryName = 'History'));
INSERT INTO BOOK_COPY (BookID, ShelfLocation)
VALUES ((SELECT BookID FROM BOOK WHERE ISBN = '978-0000000001'), 'HI-A1-01');

UPDATE BOOK SET Publisher = 'Updated Press' WHERE ISBN = '978-0000000001';
UPDATE STUDENT SET Phone = '0559999999' WHERE StudentID = 4410101;

DELETE FROM BOOK_COPY WHERE ShelfLocation = 'HI-A1-01';
DELETE FROM BOOK WHERE ISBN = '978-0000000001';

-- ---- Trigger demo 1 (FR4): lend a copy that is already borrowed ----
-- EXPECTED ERROR: Loan rejected: this copy is not available (FR4).
INSERT INTO LOAN (StudentID, CopyID, LibrarianID) VALUES (441-0101, 3, 1);

-- ---- Trigger demo 2 (FR3/FR6): lend an available copy, return it 5 days late ----
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate)
VALUES (4410101, 9, 1, '2026-11-01', '2026-11-15');
SELECT CopyID, Status FROM BOOK_COPY WHERE CopyID = 9;          -- Borrowed
UPDATE LOAN SET ReturnDate = '2026-11-20' WHERE LoanID = LAST_INSERT_ID();
SELECT CopyID, Status FROM BOOK_COPY WHERE CopyID = 9;          -- Available again
SELECT * FROM FINE ORDER BY FineID DESC LIMIT 1;                -- 5.00 SAR created

-- ---- Trigger demo 3 (FR5): reserve a book that has an available copy ----
-- EXPECTED ERROR: Reservation rejected: a copy of this book is available (FR5).
INSERT INTO RESERVATION (StudentID, BookID) VALUES (441-0101, 1);

-- ---- Trigger demo 4 (FR5): duplicate active reservation ----
-- EXPECTED ERROR: Reservation rejected: you already have an active reservation ...
INSERT INTO RESERVATION (StudentID, BookID) VALUES (441-0101, 12);

-- ---- Constraint demo: CHECK and referential integrity ----
-- EXPECTED ERROR (CHECK): negative fine
UPDATE FINE SET Amount = -1 WHERE FineID = 1;
-- EXPECTED ERROR (FOREIGN KEY RESTRICT): delete a category that still has books
DELETE FROM CATEGORY WHERE CategoryName = 'Computer Science';

ROLLBACK;
