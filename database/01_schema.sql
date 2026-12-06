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
