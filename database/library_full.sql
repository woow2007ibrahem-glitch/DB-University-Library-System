-- library_full.sql: scripts 01, 02, 03, 04 and 00 in one file (CS351 Group 5)

-- ================= 01_schema.sql =================
-- =====================================================================
-- CS351 - Fundamentals of Database Systems | Group 5
-- University Library Database - 01_schema.sql  (DDL)
-- Target DBMS: MySQL 8.0+ / MariaDB 10.5+
-- Creates the database and the 8 tables of the relational schema
-- (CATEGORY, BOOK, BOOK_COPY, STUDENT, LIBRARIAN, LOAN, RESERVATION, FINE).
-- WARNING: the first statement drops the database if it already exists.
-- =====================================================================

DROP DATABASE IF EXISTS university_library;
CREATE DATABASE university_library
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;
USE university_library;

-- ---------------------------------------------------------------------
-- CATEGORY : subject group of books (FR1)
-- ---------------------------------------------------------------------
CREATE TABLE CATEGORY (
    CategoryID    INT AUTO_INCREMENT PRIMARY KEY,
    CategoryName  VARCHAR(60)  NOT NULL UNIQUE,
    Description   VARCHAR(200)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- BOOK : catalogue record of a title (FR1)   [R1: CATEGORY 1 - N BOOK]
-- ---------------------------------------------------------------------
CREATE TABLE BOOK (
    BookID       INT AUTO_INCREMENT PRIMARY KEY,
    ISBN         VARCHAR(17)  NOT NULL UNIQUE,
    Title        VARCHAR(150) NOT NULL,
    Author       VARCHAR(100) NOT NULL,
    Publisher    VARCHAR(100),
    PublishYear  INT,
    CategoryID   INT NOT NULL,
    CONSTRAINT ck_book_year CHECK (PublishYear IS NULL OR PublishYear BETWEEN 1400 AND 2100),
    CONSTRAINT fk_book_category FOREIGN KEY (CategoryID)
        REFERENCES CATEGORY(CategoryID) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;
CREATE INDEX idx_book_title  ON BOOK(Title);
CREATE INDEX idx_book_author ON BOOK(Author);

-- ---------------------------------------------------------------------
-- BOOK_COPY : one physical copy that can be lent (FR3, FR4)
--                                            [R2: BOOK 1 - N BOOK_COPY]
-- ---------------------------------------------------------------------
CREATE TABLE BOOK_COPY (
    CopyID         INT AUTO_INCREMENT PRIMARY KEY,
    BookID         INT NOT NULL,
    ShelfLocation  VARCHAR(30),
    Status         VARCHAR(10) NOT NULL DEFAULT 'Available',
    CONSTRAINT ck_copy_status CHECK (Status IN ('Available','Borrowed','Lost')),
    CONSTRAINT fk_copy_book FOREIGN KEY (BookID)
        REFERENCES BOOK(BookID) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- STUDENT : library member, StudentID = university ID (FR2, FR7)
-- ---------------------------------------------------------------------
CREATE TABLE STUDENT (
    StudentID     INT PRIMARY KEY,
    FullName      VARCHAR(100) NOT NULL,
    Email         VARCHAR(100) NOT NULL UNIQUE,
    Phone         VARCHAR(20),
    Username      VARCHAR(40)  NOT NULL UNIQUE,
    PasswordHash  VARCHAR(255) NOT NULL
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- LIBRARIAN : library staff member (FR7)
-- ---------------------------------------------------------------------
CREATE TABLE LIBRARIAN (
    LibrarianID   INT AUTO_INCREMENT PRIMARY KEY,
    FullName      VARCHAR(100) NOT NULL,
    Email         VARCHAR(100) NOT NULL UNIQUE,
    Username      VARCHAR(40)  NOT NULL UNIQUE,
    PasswordHash  VARCHAR(255) NOT NULL
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- LOAN : one borrowing of one copy (FR3, FR6)
--   R5: STUDENT 1-N LOAN, R6: BOOK_COPY 1-N LOAN, R7: LIBRARIAN 1-N LOAN
-- ---------------------------------------------------------------------
CREATE TABLE LOAN (
    LoanID       INT AUTO_INCREMENT PRIMARY KEY,
    StudentID    INT NOT NULL,
    CopyID       INT NOT NULL,
    LibrarianID  INT NOT NULL,
    LoanDate     DATE NOT NULL DEFAULT (CURRENT_DATE),
    DueDate      DATE NOT NULL DEFAULT (CURRENT_DATE + INTERVAL 14 DAY),
    ReturnDate   DATE NULL,
    CONSTRAINT ck_loan_dates CHECK (DueDate >= LoanDate
                                    AND (ReturnDate IS NULL OR ReturnDate >= LoanDate)),
    CONSTRAINT fk_loan_student   FOREIGN KEY (StudentID)   REFERENCES STUDENT(StudentID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_loan_copy      FOREIGN KEY (CopyID)      REFERENCES BOOK_COPY(CopyID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_loan_librarian FOREIGN KEY (LibrarianID) REFERENCES LIBRARIAN(LibrarianID)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;
CREATE INDEX idx_loan_return ON LOAN(ReturnDate);

-- ---------------------------------------------------------------------
-- RESERVATION : request for a book whose copies are all borrowed (FR5)
--   R3: BOOK 1-N RESERVATION, R4: STUDENT 1-N RESERVATION
-- ---------------------------------------------------------------------
CREATE TABLE RESERVATION (
    ReservationID    INT AUTO_INCREMENT PRIMARY KEY,
    StudentID        INT NOT NULL,
    BookID           INT NOT NULL,
    ReservationDate  DATE NOT NULL DEFAULT (CURRENT_DATE),
    Status           VARCHAR(10) NOT NULL DEFAULT 'Active',
    CONSTRAINT ck_res_status CHECK (Status IN ('Active','Fulfilled','Cancelled')),
    CONSTRAINT fk_res_student FOREIGN KEY (StudentID) REFERENCES STUDENT(StudentID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_res_book    FOREIGN KEY (BookID)    REFERENCES BOOK(BookID)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- FINE : penalty for a late return, 1:1 with LOAN (FR6, FR8)   [R8]
-- ---------------------------------------------------------------------
CREATE TABLE FINE (
    FineID      INT AUTO_INCREMENT PRIMARY KEY,
    LoanID      INT NOT NULL UNIQUE,
    Amount      DECIMAL(6,2) NOT NULL,
    IssueDate   DATE NOT NULL,
    PaidStatus  VARCHAR(6) NOT NULL DEFAULT 'Unpaid',
    CONSTRAINT ck_fine_amount CHECK (Amount >= 0),
    CONSTRAINT ck_fine_paid   CHECK (PaidStatus IN ('Unpaid','Paid')),
    CONSTRAINT fk_fine_loan FOREIGN KEY (LoanID) REFERENCES LOAN(LoanID)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ================= 02_triggers.sql =================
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

-- ================= 03_sample_data.sql =================
-- =====================================================================
-- 03_sample_data.sql : meaningful sample (not real) data
-- 8 categories, 22 books, 36 copies, 12 students, 3 librarians,
-- 35 loans, 7 fines (created by the trigger), 9 reservations.
-- Run after 01_schema.sql and 02_triggers.sql.
-- Loans are inserted as open loans and then returned with UPDATE, so the
-- triggers set the copy status and create the late-return fines (FR3, FR6).
-- ISBN values are illustrative sample values.
-- Demo passwords (hashed below with PBKDF2-SHA256):
--     students   : Student@123        librarians : Librarian@123
-- =====================================================================
USE university_library;

-- CATEGORY
INSERT INTO CATEGORY (CategoryName, Description) VALUES
  ('Computer Science', 'Databases, algorithms, networks, operating systems and software engineering'),
  ('Mathematics', 'Calculus, linear algebra and discrete mathematics'),
  ('Engineering', 'Mechanics and electrical engineering fundamentals'),
  ('Physics', 'General and university physics'),
  ('Business & Management', 'Marketing, economics and management'),
  ('Islamic Studies', 'Hadith, history and Islamic thought'),
  ('Arabic Literature', 'Modern Arabic novels in translation'),
  ('English Language', 'Grammar, writing and style guides');

-- BOOK
INSERT INTO BOOK (ISBN, Title, Author, Publisher, PublishYear, CategoryID) VALUES
  ('978-0133970777', 'Fundamentals of Database Systems', 'Ramez Elmasri, Shamkant B. Navathe', 'Pearson', 2016, 1),
  ('978-0078022159', 'Database System Concepts', 'Abraham Silberschatz, Henry F. Korth, S. Sudarshan', 'McGraw-Hill', 2019, 1),
  ('978-0262033848', 'Introduction to Algorithms', 'Thomas H. Cormen, Charles E. Leiserson, Ronald L. Rivest, Clifford Stein', 'MIT Press', 2009, 1),
  ('978-1119800361', 'Operating System Concepts', 'Abraham Silberschatz, Peter B. Galvin, Greg Gagne', 'Wiley', 2021, 1),
  ('978-0132126953', 'Computer Networks', 'Andrew S. Tanenbaum, David J. Wetherall', 'Pearson', 2010, 1),
  ('978-0132350884', 'Clean Code', 'Robert C. Martin', 'Prentice Hall', 2008, 1),
  ('978-0134610993', 'Artificial Intelligence: A Modern Approach', 'Stuart Russell, Peter Norvig', 'Pearson', 2020, 1),
  ('978-1285741550', 'Calculus: Early Transcendentals', 'James Stewart', 'Cengage', 2015, 2),
  ('978-1259676512', 'Discrete Mathematics and Its Applications', 'Kenneth H. Rosen', 'McGraw-Hill', 2018, 2),
  ('978-0321982384', 'Linear Algebra and Its Applications', 'David C. Lay', 'Pearson', 2015, 2),
  ('978-0133918922', 'Engineering Mechanics: Statics', 'R. C. Hibbeler', 'Pearson', 2015, 3),
  ('978-0078028229', 'Fundamentals of Electric Circuits', 'Charles K. Alexander, Matthew N. O. Sadiku', 'McGraw-Hill', 2016, 3),
  ('978-0321973610', 'University Physics', 'Hugh D. Young, Roger A. Freedman', 'Pearson', 2015, 4),
  ('978-1118230718', 'Fundamentals of Physics', 'David Halliday, Robert Resnick, Jearl Walker', 'Wiley', 2013, 4),
  ('978-0133856460', 'Marketing Management', 'Philip Kotler, Kevin Lane Keller', 'Pearson', 2015, 5),
  ('978-1305585126', 'Principles of Economics', 'N. Gregory Mankiw', 'Cengage', 2017, 5),
  ('978-9960897516', 'Riyad as-Salihin', 'Imam al-Nawawi', 'Dar-us-Salam', 1999, 6),
  ('978-0691166285', 'The Muqaddimah', 'Ibn Khaldun', 'Princeton University Press', 2015, 6),
  ('978-0143107811', 'Season of Migration to the North', 'Tayeb Salih', 'Penguin Classics', 2010, 7),
  ('978-0394758725', 'Cities of Salt', 'Abdul Rahman Munif', 'Vintage', 1989, 7),
  ('978-1108457651', 'English Grammar in Use', 'Raymond Murphy', 'Cambridge University Press', 2019, 8),
  ('978-0205309023', 'The Elements of Style', 'William Strunk Jr., E. B. White', 'Pearson', 1999, 8);

-- BOOK_COPY (Status defaults to 'Available')
INSERT INTO BOOK_COPY (BookID, ShelfLocation) VALUES
  (1, 'CS-A1-01'),
  (1, 'CS-A1-02'),
  (1, 'CS-A1-03'),
  (2, 'CS-A1-04'),
  (2, 'CS-A1-05'),
  (3, 'CS-A1-06'),
  (3, 'CS-A1-07'),
  (4, 'CS-A1-08'),
  (4, 'CS-A2-01'),
  (5, 'CS-A2-02'),
  (6, 'CS-A2-03'),
  (6, 'CS-A2-04'),
  (7, 'CS-A2-05'),
  (7, 'CS-A2-06'),
  (8, 'MA-A1-01'),
  (8, 'MA-A1-02'),
  (9, 'MA-A1-03'),
  (9, 'MA-A1-04'),
  (10, 'MA-A1-05'),
  (11, 'EN-A1-01'),
  (11, 'EN-A1-02'),
  (12, 'EN-A1-03'),
  (13, 'PH-A1-01'),
  (13, 'PH-A1-02'),
  (14, 'PH-A1-03'),
  (15, 'BM-A1-01'),
  (15, 'BM-A1-02'),
  (16, 'BM-A1-03'),
  (17, 'IS-A1-01'),
  (17, 'IS-A1-02'),
  (18, 'IS-A1-03'),
  (19, 'AL-A1-01'),
  (20, 'AL-A1-02'),
  (21, 'EL-A1-01'),
  (21, 'EL-A1-02'),
  (22, 'EL-A1-03');

-- STUDENT
INSERT INTO STUDENT (StudentID, FullName, Email, Phone, Username, PasswordHash) VALUES
  (441-0101, 'Faisal Al-Harbi', 'faisal@student.example.edu', '055123001', 'faisal', 'pbkdf2:sha256:1000000$6JOrb8jjJYU7awO2$4eb8d07a363a8cc08d3194cd06a08ab67f07047bf8d1745abbb4e2d02d5681fa'),
  (441-0102, 'Noura Al-Qahtani', 'noura@student.example.edu', '055123002', 'noura', 'pbkdf2:sha256:1000000$hwp1ZRKgP7RhzBWG$001f6fbfcf2f0ebaae28172b3a05d6fcc63a598f8786db6998d2cc64dde453be'),
  (441-0103, 'Khalid Al-Otaibi', 'khalid@student.example.edu', '055123003', 'khalid', 'pbkdf2:sha256:1000000$J5eH6UbGEyKwgy5q$574a881d82d9eeb0f2ded40054abbff25deffeaac4c7ec12461d7ac7a57225c2'),
  (441-0104, 'Maha Al-Zahrani', 'maha@student.example.edu', '055123004', 'maha', 'pbkdf2:sha256:1000000$Kmy4pvc28wfz4qwE$fdc8e91f8a48d6eabfbaa7fd2f7c313a9be9f8d94d57e70b184131097f3c638d'),
  (441-0105, 'Omar Al-Ghamdi', 'omar@student.example.edu', '055123005', 'omar', 'pbkdf2:sha256:1000000$mDQgcWBmgarugPOV$eae3cf81d9c97a3cb2fe5e3eb98632b4a85094e862f282273ce8f6e9d892e498'),
  (441-0106, 'Reem Al-Shehri', 'reem@student.example.edu', '055123006', 'reem', 'pbkdf2:sha256:1000000$7ILWB6MPlg6EV8KC$87fc03f954419be7ca63b09eb3bc8053f373b702527e7978af9373114f4e581f'),
  (441-0107, 'Yousef Al-Dosari', 'yousef@student.example.edu', '055123007', 'yousef', 'pbkdf2:sha256:1000000$Bi9pSjkdvGeDzFk3$4e982040f32d2aac7f621b2640dd888f048c03fa17d19fbdea3c39c3a8112eec'),
  (441-0108, 'Lama Al-Mutairi', 'lama@student.example.edu', '055123008', 'lama', 'pbkdf2:sha256:1000000$kV32UGDGcy9Rqo3u$93fd3102db2f980fa2d46fd15294882b6082f17f6c9d07c0ec007ff8580ab3ab'),
  (441-0109, 'Turki Al-Shammari', 'turki@student.example.edu', '055123009', 'turki', 'pbkdf2:sha256:1000000$sYMf1kWxv9P5ViTg$1b2a3032229ceffa10267ab30b16d4423ed20efc5175ca32ba31959ab43bd2ac'),
  (441-0110, 'Hessa Al-Anazi', 'hessa@student.example.edu', '055123010', 'hessa', 'pbkdf2:sha256:1000000$kyTiNyquTVUhhl44$f6954d563ce57e77cb96fd58309510f3d85f6f1ba1e9ff03f7980ac0e7634b0e'),
  (441-0111, 'Badr Al-Juhani', 'badr@student.example.edu', '055123011', 'badr', 'pbkdf2:sha256:1000000$gPqwLkGexODHXbwY$f21a6161ce17aee3a794f3bb2a7750e8fc08ece9da36ca98d56a229e72b6d47e'),
  (441-0112, 'Dana Al-Subaie', 'dana@student.example.edu', '055123012', 'dana', 'pbkdf2:sha256:1000000$hY3t1i8JmnIbI2Jv$016c60d4bc6f7702234e2c8cc0d38dcf29b1c967953cee348a281b7dadbfb6f0');

-- LIBRARIAN
INSERT INTO LIBRARIAN (FullName, Email, Username, PasswordHash) VALUES
  ('Mohammed Al-Rasheed', 'mohammed@library.example.edu', 'mohammed', 'pbkdf2:sha256:1000000$AjCG5RJs5iYTGJzA$ceb3479564358f77ae9e8a470f87682a11fa8f1ab25c4fb736144f2544d7c5fc'),
  ('Laila Al-Mansour', 'laila@library.example.edu', 'laila', 'pbkdf2:sha256:1000000$YJQIGlt9NLxXR7xv$b80f09cceb0a2693615d104565e581264310592c7aa8289c15c37d576376c387'),
  ('Hamad Al-Khalidi', 'hamad@library.example.edu', 'hamad', 'pbkdf2:sha256:1000000$N6cfCL5wGBqdHTIK$d43806ffe9a1f725d1c839c61a7b54e540b8870ced77dbf20060613ab402f788');

-- LOAN: insert the open loan, then return it (triggers update copy status / create fines)
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0101, 1, 1, '2026-09-14', '2026-09-28');
UPDATE LOAN SET ReturnDate = '2026-09-27' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0102, 4, 2, '2026-09-15', '2026-09-29');
UPDATE LOAN SET ReturnDate = '2026-09-28' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0103, 6, 1, '2026-09-16', '2026-09-30');
UPDATE LOAN SET ReturnDate = '2026-09-30' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0104, 11, 3, '2026-09-20', '2026-10-04');
UPDATE LOAN SET ReturnDate = '2026-10-02' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0105, 15, 2, '2026-09-21', '2026-10-05');
UPDATE LOAN SET ReturnDate = '2026-10-05' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0106, 20, 1, '2026-09-22', '2026-10-06');
UPDATE LOAN SET ReturnDate = '2026-10-04' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0107, 23, 3, '2026-09-27', '2026-10-11');
UPDATE LOAN SET ReturnDate = '2026-10-08' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0108, 26, 2, '2026-09-28', '2026-10-12');
UPDATE LOAN SET ReturnDate = '2026-10-10' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0109, 2, 1, '2026-09-29', '2026-10-13');
UPDATE LOAN SET ReturnDate = '2026-10-18' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0110, 5, 2, '2026-10-01', '2026-10-15');
UPDATE LOAN SET ReturnDate = '2026-10-22' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0101, 13, 3, '2026-10-03', '2026-10-17');
UPDATE LOAN SET ReturnDate = '2026-10-20' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0111, 29, 1, '2026-10-05', '2026-10-19');
UPDATE LOAN SET ReturnDate = '2026-10-29' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0103, 34, 2, '2026-10-06', '2026-10-20');
UPDATE LOAN SET ReturnDate = '2026-10-24' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0106, 17, 1, '2026-10-10', '2026-10-24');
UPDATE LOAN SET ReturnDate = '2026-11-02' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0102, 1, 2, '2026-10-12', '2026-10-26');
UPDATE LOAN SET ReturnDate = '2026-10-25' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0104, 6, 1, '2026-10-14', '2026-10-28');
UPDATE LOAN SET ReturnDate = '2026-10-27' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0108, 4, 3, '2026-10-18', '2026-11-01');
UPDATE LOAN SET ReturnDate = '2026-11-01' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0105, 11, 2, '2026-10-20', '2026-11-03');
UPDATE LOAN SET ReturnDate = '2026-11-03' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0112, 15, 1, '2026-10-22', '2026-11-05');
UPDATE LOAN SET ReturnDate = '2026-11-04' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0107, 2, 3, '2026-10-25', '2026-11-08');
UPDATE LOAN SET ReturnDate = '2026-11-08' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0109, 10, 2, '2026-10-26', '2026-11-09');
UPDATE LOAN SET ReturnDate = '2026-11-09' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0110, 3, 1, '2026-10-30', '2026-11-13');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0111, 7, 2, '2026-11-02', '2026-11-16');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0109, 30, 3, '2026-11-05', '2026-11-19');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0106, 28, 1, '2026-11-10', '2026-11-24');
UPDATE LOAN SET ReturnDate = '2026-11-22' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0107, 32, 2, '2026-11-12', '2026-11-26');
UPDATE LOAN SET ReturnDate = '2026-11-30' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0108, 33, 3, '2026-11-15', '2026-11-29');
UPDATE LOAN SET ReturnDate = '2026-11-27' WHERE LoanID = LAST_INSERT_ID();
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0105, 34, 2, '2026-11-24', '2026-12-08');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0102, 13, 1, '2026-11-26', '2026-12-10');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0103, 8, 2, '2026-11-28', '2026-12-12');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0110, 22, 1, '2026-11-30', '2026-12-14');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0112, 20, 3, '2026-12-01', '2026-12-15');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0104, 26, 1, '2026-12-02', '2026-12-16');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0111, 32, 2, '2026-12-03', '2026-12-17');
INSERT INTO LOAN (StudentID, CopyID, LibrarianID, LoanDate, DueDate) VALUES (441-0112, 25, 3, '2026-11-20', '2026-12-04');

-- FINE: three of the automatically created fines are paid
UPDATE FINE SET PaidStatus = 'Paid' WHERE FineID IN (1, 2, 3);

-- BOOK_COPY: the only copy of 'The Elements of Style' is lost
UPDATE BOOK_COPY SET Status = 'Lost' WHERE CopyID = 36;

-- RESERVATION (after the loans, so the trigger sees no available copy for Active ones)
INSERT INTO RESERVATION (StudentID, BookID, ReservationDate, Status) VALUES
  (441-0109, 1, '2026-10-05', 'Fulfilled'),
  (441-0106, 3, '2026-10-08', 'Fulfilled'),
  (441-0107, 7, '2026-11-01', 'Cancelled'),
  (441-0102, 22, '2026-11-15', 'Cancelled'),
  (441-0101, 12, '2026-12-01', 'Active'),
  (441-0105, 14, '2026-12-02', 'Active'),
  (441-0108, 12, '2026-12-03', 'Active'),
  (441-0104, 22, '2026-12-03', 'Active'),
  (441-0103, 19, '2026-12-04', 'Active');

-- ================= 04_views.sql =================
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

-- ================= 00_create_app_user.sql =================
-- =====================================================================
-- 00_create_app_user.sql : least-privilege MySQL account used by the web app
-- Run as an administrator (root).  Change the password before real use,
-- and put the same password in app/.env (DB_PASSWORD).
-- The application only needs SELECT / INSERT / UPDATE / DELETE.
-- =====================================================================
CREATE USER IF NOT EXISTS 'library_app'@'localhost' IDENTIFIED BY 'library_pass';
CREATE USER IF NOT EXISTS 'library_app'@'127.0.0.1' IDENTIFIED BY 'library_pass';
ALTER USER 'library_app'@'localhost' IDENTIFIED BY 'library_pass';
ALTER USER 'library_app'@'127.0.0.1' IDENTIFIED BY 'library_pass';
GRANT SELECT, INSERT, UPDATE, DELETE ON university_library.* TO 'library_app'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON university_library.* TO 'library_app'@'127.0.0.1';
FLUSH PRIVILEGES;
