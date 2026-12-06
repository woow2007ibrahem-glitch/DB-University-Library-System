"""Create a password hash to store in STUDENT.PasswordHash or LIBRARIAN.PasswordHash.

Usage:  python hash_password.py            (asks for the password)
        python hash_password.py MyPass@1   (password on the command line)
"""
import getpass
import sys

from werkzeug.security import generate_password_hash

password = sys.argv[1] if len(sys.argv) > 1 else getpass.getpass("Password: ")
print(generate_password_hash(password, method="pbkdf2:sha256"))
