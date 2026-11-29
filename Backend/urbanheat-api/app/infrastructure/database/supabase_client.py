
"""
Supabase client initialization.

Infrastructure Layer:
Responsible for creating and providing the Supabase client.
"""

import os
from functools import lru_cache
from pathlib import Path

from dotenv import load_dotenv
from supabase import Client, create_client


# Resolve Backend project root:
# Backend/urbanheat-api/
PROJECT_ROOT = Path(__file__).resolve().parents[3]

# Load environment variables from Backend/urbanheat-api/.env
load_dotenv(
    dotenv_path=PROJECT_ROOT / ".env",
    override=False,
)


@lru_cache(maxsize=1)
def get_supabase_client() -> Client:
    """
    Return a cached Supabase client instance.

    The client uses server-side credentials.
    Never expose this client or its secret key to Flutter.
    """

    supabase_url = os.getenv("SUPABASE_URL")
    supabase_secret_key = os.getenv("SUPABASE_SECRET_KEY")

    missing_variables = []

    if not supabase_url:
        missing_variables.append("SUPABASE_URL")

    if not supabase_secret_key:
        missing_variables.append("SUPABASE_SECRET_KEY")

    if missing_variables:
        raise RuntimeError(
            "Missing required environment variables: "
            + ", ".join(missing_variables)
        )

    try:
        client = create_client(
            supabase_url,
            supabase_secret_key,
        )

        return client

    except Exception as error:
        raise RuntimeError(
            "Failed to initialize Supabase client."
        ) from error
