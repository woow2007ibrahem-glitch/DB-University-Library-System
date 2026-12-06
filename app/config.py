"""Application settings. Values come from environment variables or a .env file."""
import os

try:                                    # optional: load app/.env if python-dotenv is installed
    from dotenv import load_dotenv
    load_dotenv()
except ImportError:
    pass

DB_HOST = os.getenv("DB_HOST", "127.0.0.1")
DB_PORT = int(os.getenv("DB_PORT", "3306"))
DB_USER = os.getenv("DB_USER", "library_app")
DB_PASSWORD = os.getenv("DB_PASSWORD", "library_pass")
DB_NAME = os.getenv("DB_NAME", "university_library")
SECRET_KEY = os.getenv("SECRET_KEY", "dev-only-change-me")
