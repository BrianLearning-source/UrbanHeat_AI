"""Development-only CLI helper to insert one real test notification into Supabase.

Usage:
    .venv_ml/Scripts/python.exe Backend/create_test_notification.py --user-id <AUTH_USER_UUID>

Reads SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY from Backend/.env.
Never run automatically in production and never expose the service role key to Flutter.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from supabase import create_client

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from Backend.api.config import settings


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Insert one development test notification for a specific user."
    )
    parser.add_argument(
        "--user-id",
        required=True,
        help="Supabase auth.users UUID for the target user.",
    )
    parser.add_argument(
        "--title",
        default="UrbanHeat AI Test Notification",
        help="Notification title.",
    )
    parser.add_argument(
        "--message",
        default="Development test notification from Supabase backend.",
        help="Notification message body.",
    )
    parser.add_argument(
        "--type",
        default="system",
        help="Notification type (e.g. heat_alert, planning, system).",
    )
    parser.add_argument(
        "--target-route",
        default="/heatmap",
        help="Optional Flutter route path when tapped.",
    )
    parser.add_argument(
        "--confirm-dev",
        action="store_true",
        help="Required flag confirming this is an explicit development test insert.",
    )
    args = parser.parse_args()

    if not args.confirm_dev:
        print(
            "Refusing to insert without --confirm-dev. "
            "Pass --confirm-dev explicitly for development testing.",
            file=sys.stderr,
        )
        return 2

    if not settings.supabase_url or not settings.supabase_service_role_key:
        print(
            "Error: SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set in Backend/.env.",
            file=sys.stderr,
        )
        return 1

    client = create_client(settings.supabase_url, settings.supabase_service_role_key)
    payload = {
        "user_id": args.user_id,
        "title": args.title,
        "message": args.message,
        "type": args.type,
        "is_read": False,
        "target_route": args.target_route,
    }
    try:
        response = client.table("notifications").insert(payload).execute()
    except Exception as exc:
        print(
            "Error: Failed to insert test notification. "
            "Verify that supabase/migrations/20261210153000_create_notifications_table.sql "
            f"has been applied. ({type(exc).__name__})",
            file=sys.stderr,
        )
        return 1
    rows = getattr(response, "data", None) or []
    if not rows:
        print("Error: Insert returned no rows.", file=sys.stderr)
        return 1

    created = rows[0]
    print(
        f"Created test notification id={created.get('id')} for user_id={args.user_id}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
