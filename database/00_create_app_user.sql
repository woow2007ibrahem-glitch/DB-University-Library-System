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