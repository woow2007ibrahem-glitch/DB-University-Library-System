-- =====================================================================
-- 02_triggers.sql : business rules enforced inside the database
--   FR4 : no loan without an available copy; copy status kept in sync
--   FR6 : automatic fine for late returns (daily rate 1.00 SAR)
--   FR5 : reservation only when no copy is available; no duplicates
-- Run after 01_schema.sql.  DELIMITER is needed for the mysql client.
-- =====================================================================
USE university_library;

DROP TRIGGER IF EXISTS trg_loan_before_insert;
DROP TRIGGER IF EXISTS trg_loan_after_insert;
DROP TRIGGER IF EXISTS trg_loan_after_update;
DROP TRIGGER IF EXISTS trg_reservation_before_insert;

DELIMITER $$

-- (1) FR4: refuse a loan if the copy is not 'Available'
CREATE TRIGGER trg_loan_before_insert
BEFORE INSERT ON LOAN
FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(10);
    SET v_status = (SELECT Status FROM BOOK_COPY WHERE CopyID = NEW.CopyID);
    IF v_status IS NULL OR v_status <> 'Available' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Loan rejected: this copy is not available (FR4).';
    END IF;
END$$

-- (2) FR3: a new open loan marks the copy as 'Borrowed'
CREATE TRIGGER trg_loan_after_insert
AFTER INSERT ON LOAN
FOR EACH ROW
BEGIN
    IF NEW.ReturnDate IS NULL THEN
        UPDATE BOOK_COPY SET Status = 'Borrowed' WHERE CopyID = NEW.CopyID;
    END IF;
END$$

-- (3) FR3 + FR6: on return, free the copy and create a fine if the return is late
CREATE TRIGGER trg_loan_after_update
AFTER UPDATE ON LOAN
FOR EACH ROW
BEGIN
    DECLARE v_daily_rate DECIMAL(5,2) DEFAULT 1.00;   -- SAR per late day (configurable)
    IF OLD.ReturnDate IS NULL AND NEW.ReturnDate IS NOT NULL THEN
        UPDATE BOOK_COPY SET Status = 'Available'
         WHERE CopyID = NEW.CopyID AND Status = 'Borrowed';
        IF NEW.ReturnDate > NEW.DueDate THEN
            INSERT INTO FINE (LoanID, Amount, IssueDate, PaidStatus)
            VALUES (NEW.LoanID,
                    DATEDIFF(NEW.ReturnDate, NEW.DueDate) * v_daily_rate,
                    NEW.ReturnDate,
                    'Unpaid');
        END IF;
    END IF;
END$$

-- (4) FR5: reservation rules (only checked for new 'Active' reservations)
CREATE TRIGGER trg_reservation_before_insert
BEFORE INSERT ON RESERVATION
FOR EACH ROW
BEGIN
    IF NEW.Status = 'Active' THEN
        IF EXISTS (SELECT 1 FROM BOOK_COPY
                    WHERE BookID = NEW.BookID AND Status = 'Available') THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Reservation rejected: a copy of this book is available (FR5).';
        END IF;
        IF EXISTS (SELECT 1 FROM RESERVATION
                    WHERE StudentID = NEW.StudentID AND BookID = NEW.BookID
                      AND Status = 'Active') THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Reservation rejected: you already have an active reservation for this book.';
        END IF;
    END IF;
END$$

DELIMITER ;
