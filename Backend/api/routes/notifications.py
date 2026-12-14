"""Notification dispatch endpoint.

Supabase stores the inbox, preferences and device tokens. Firebase Cloud
Messaging is only used for delivery. Dispatch is guarded by an atomic claim in
`notification_dispatch_events` so an `event_key` cannot be processed twice
concurrently, even when the user has in-app notifications disabled.
"""

from __future__ import annotations

import json
import logging
import secrets
import time
from pathlib import Path
from typing import Any, Callable, Literal

import httpx
from fastapi import APIRouter, Header, HTTPException
from google.auth.transport.requests import Request
from google.oauth2 import service_account
from pydantic import BaseModel, Field, field_validator
from supabase import Client, create_client

from api.config import settings

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/notifications", tags=["notifications"])

_FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
_supabase_client_instance: Client | None = None


class NotificationDispatchRequest(BaseModel):
    user_id: str = Field(min_length=1)
    event_key: str = Field(min_length=1)
    type: str = Field(default="system", min_length=1)
    title: str = Field(min_length=1)
    message: str = Field(min_length=1)
    action_route: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)

    @field_validator("user_id", "event_key")
    @classmethod
    def strip_required_identifier(cls, value: str) -> str:
        stripped = value.strip()
        if not stripped:
            raise ValueError("must not be blank")
        return stripped


class NotificationDispatchResponse(BaseModel):
    accepted: bool = True
    duplicate: bool = False
    retried: bool = False
    in_app_saved: bool = False
    push_dispatched: bool = False
    fcm_configured: bool = False
    tokens_targeted: int = 0
    tokens_delivered: int = 0
    tokens_invalidated: int = 0
    dispatch_status: Literal["processing", "sent", "failed", "duplicate"] = (
        "processing"
    )
    push_status: Literal[
        "pending",
        "skipped",
        "no_tokens",
        "not_configured",
        "sent",
        "partial",
        "failed",
        "invalid_tokens",
    ] = "pending"
    attempt_count: int = 0
    event_id: str | None = None
    ledger_updated: bool = True
    detail: str


SendResult = tuple[bool, bool]


class _FcmAuthExpired(Exception):
    """The access token was rejected by FCM and should be refreshed once."""


@router.post("/dispatch", response_model=NotificationDispatchResponse)
def dispatch_notification(
    payload: NotificationDispatchRequest,
    x_notification_dispatch_secret: str | None = Header(default=None),
) -> NotificationDispatchResponse:
    configured_secret = settings.notification_dispatch_secret
    if not configured_secret or not configured_secret.strip():
        raise HTTPException(
            status_code=503,
            detail="Notification dispatch is not configured.",
        )

    supplied_secret = x_notification_dispatch_secret or ""
    if not secrets.compare_digest(
        supplied_secret.encode("utf-8"), configured_secret.encode("utf-8")
    ):
        raise HTTPException(status_code=401, detail="Invalid dispatch secret.")

    if not settings.has_credentials:
        raise HTTPException(
            status_code=503, detail="Supabase credentials are not configured."
        )

    client = _supabase_client()
    service_account_info = _load_fcm_service_account()
    try:
        return dispatch_notification_event(
            payload,
            client=client,
            service_account_info=service_account_info,
        )
    except HTTPException:
        raise
    except Exception as exc:
        logger.error("Notification dispatch failed: %s", type(exc).__name__)
        raise HTTPException(
            status_code=500, detail="Notification dispatch failed."
        ) from exc


def dispatch_notification_event(
    payload: NotificationDispatchRequest,
    *,
    client: Client,
    service_account_info: dict[str, Any] | None,
    send_fn: Callable[..., SendResult] | None = None,
    token_fn: Callable[[dict[str, Any]], str] | None = None,
) -> NotificationDispatchResponse:
    send_fn = send_fn or _send_fcm_v1
    token_fn = token_fn or _get_fcm_access_token
    claim = _claim_event(client, payload)

    claimed = bool(claim.get("claimed"))
    event_id = _optional_string(claim.get("event_id"))
    claim_token = _optional_string(claim.get("claim_token"))
    out_status = str(claim.get("out_status") or "failed")
    attempt_count = _safe_int(claim.get("attempt_count"))
    duplicate = not claimed
    retried = claimed and attempt_count > 1

    in_app_saved = bool(claim.get("in_app_saved"))
    delivered_ids = _string_set(claim.get("delivered_token_ids"))
    invalidated_ids = _string_set(claim.get("invalidated_token_ids"))
    prior_targeted = _safe_int(claim.get("tokens_targeted"))
    fcm_configured = bool(service_account_info and service_account_info.get("project_id"))

    if duplicate:
        return NotificationDispatchResponse(
            accepted=True,
            duplicate=True,
            retried=False,
            in_app_saved=in_app_saved,
            push_dispatched=False,
            fcm_configured=fcm_configured,
            tokens_targeted=prior_targeted,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            dispatch_status="duplicate",
            push_status=_safe_push_status(claim.get("push_status")),
            attempt_count=attempt_count,
            event_id=event_id,
            detail=_duplicate_detail(
                out_status,
                attempt_count,
                settings.notification_dispatch_max_attempts,
            ),
        )

    if not event_id or not claim_token:
        raise HTTPException(
            status_code=503,
            detail="Notification dispatch ledger returned an invalid claim.",
        )

    def finalize(
        *,
        status: Literal["sent", "failed"],
        push_status: str,
        tokens_targeted: int,
        last_error: str | None,
    ) -> bool:
        return _finalize_event(
            client,
            event_id=event_id,
            claim_token=claim_token,
            status=status,
            in_app_saved=in_app_saved,
            push_status=push_status,
            tokens_targeted=tokens_targeted,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            delivered_token_ids=sorted(delivered_ids),
            invalidated_token_ids=sorted(invalidated_ids),
            last_error=last_error,
            retry_delay_seconds=(
                settings.notification_dispatch_retry_delay_seconds
                if status == "failed"
                else 0
            ),
        )

    def failure(
        *,
        push_status: str,
        detail: str,
        last_error: str,
        tokens_targeted: int = 0,
    ) -> NotificationDispatchResponse:
        ledger_updated = finalize(
            status="failed",
            push_status=push_status,
            tokens_targeted=tokens_targeted,
            last_error=last_error,
        )
        return NotificationDispatchResponse(
            accepted=True,
            duplicate=False,
            retried=retried,
            in_app_saved=in_app_saved,
            push_dispatched=False,
            fcm_configured=fcm_configured,
            tokens_targeted=tokens_targeted,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            dispatch_status="failed",
            push_status=_safe_push_status(push_status),
            attempt_count=attempt_count,
            event_id=event_id,
            ledger_updated=ledger_updated,
            detail=_ledger_detail(detail, ledger_updated),
        )

    try:
        preferences = (
            client.table("user_notification_preferences")
            .select("in_app_enabled,push_enabled")
            .eq("user_id", payload.user_id)
            .limit(1)
            .execute()
        )
        preference_rows = getattr(preferences, "data", None) or []
    except Exception as exc:
        logger.exception("Unable to save in-app notification")
        return failure(
            push_status="failed",
            detail="Unable to load notification preferences; push was not attempted.",
            last_error="preferences_lookup_failed",
        )

    in_app_enabled = True
    push_enabled = True
    if preference_rows:
        in_app_enabled = bool(preference_rows[0].get("in_app_enabled", True))
        push_enabled = bool(preference_rows[0].get("push_enabled", True))

    
    if in_app_enabled and not in_app_saved:
        try:
            client.table("notifications").insert(
                {
                    "user_id": payload.user_id,
                    "title": payload.title,
                    "message": payload.message,
                    "type": payload.type,
                    "target_route": payload.action_route,
                    "event_key": payload.event_key,
                }
            ).execute()
            in_app_saved = True
        except Exception as exc:
            if _is_duplicate_violation(exc):
                in_app_saved = True
            else:
                logger.exception(
                    "Unable to save in-app notification"
                )
                return failure(
                    push_status="skipped",
                    detail=(
                        "In-app notification could not be saved; "
                        "push was not attempted and the event will be retried."
                    ),
                    last_error="in_app_insert_failed",
                )


    if not push_enabled:
        ledger_updated = finalize(
            status="sent",
            push_status="skipped",
            tokens_targeted=prior_targeted,
            last_error=None,
        )
        return NotificationDispatchResponse(
            accepted=True,
            duplicate=False,
            retried=retried,
            in_app_saved=in_app_saved,
            push_dispatched=len(delivered_ids) > 0,
            fcm_configured=fcm_configured,
            tokens_targeted=prior_targeted,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            dispatch_status="sent",
            push_status="skipped",
            attempt_count=attempt_count,
            event_id=event_id,
            ledger_updated=ledger_updated,
            detail=_ledger_detail(
                "Push notifications are disabled by the user's preference.", ledger_updated
            ),
        )

    try:
        tokens_response = (
            client.table("user_device_tokens")
            .select("id,token")
            .eq("user_id", payload.user_id)
            .eq("is_active", True)
            .execute()
        )
        token_rows = getattr(tokens_response, "data", None) or []
    except Exception as exc:
        logger.warning("Unable to load device tokens: %s", type(exc).__name__)
        return failure(
            push_status="failed",
            detail="Unable to load device tokens; push was not attempted.",
            last_error="device_tokens_lookup_failed",
        )

    tokens_targeted = len(token_rows)
    pending_rows = [
        row
        for row in token_rows
        if str(row.get("id") or "") not in delivered_ids
        and str(row.get("id") or "") not in invalidated_ids
    ]

    if not token_rows:
        ledger_updated = finalize(
            status="sent",
            push_status="no_tokens",
            tokens_targeted=0,
            last_error=None,
        )
        return NotificationDispatchResponse(
            accepted=True,
            duplicate=False,
            retried=retried,
            in_app_saved=in_app_saved,
            push_dispatched=False,
            fcm_configured=fcm_configured,
            tokens_targeted=0,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            dispatch_status="sent",
            push_status="no_tokens",
            attempt_count=attempt_count,
            event_id=event_id,
            ledger_updated=ledger_updated,
            detail=_ledger_detail(
                "No active device tokens are registered for this user.", ledger_updated
            ),
        )

    if not pending_rows:
        ledger_updated = finalize(
            status="sent",
            push_status="sent" if delivered_ids else "no_tokens",
            tokens_targeted=tokens_targeted,
            last_error=None,
        )
        return NotificationDispatchResponse(
            accepted=True,
            duplicate=False,
            retried=retried,
            in_app_saved=in_app_saved,
            push_dispatched=bool(delivered_ids),
            fcm_configured=fcm_configured,
            tokens_targeted=tokens_targeted,
            tokens_delivered=len(delivered_ids),
            tokens_invalidated=len(invalidated_ids),
            dispatch_status="sent",
            push_status="sent" if delivered_ids else "no_tokens",
            attempt_count=attempt_count,
            event_id=event_id,
            ledger_updated=ledger_updated,
            detail=_ledger_detail(
                "All device tokens were already processed by an earlier attempt.",
                ledger_updated,
            ),
        )

    if not fcm_configured:
        return failure(
            push_status="not_configured",
            detail="FCM service-account credentials are not configured.",
            last_error="fcm_not_configured",
            tokens_targeted=tokens_targeted,
        )

    project_id = str(service_account_info.get("project_id"))
    try:
        access_token = token_fn(service_account_info)
    except Exception as exc:
        logger.warning("Unable to obtain FCM access token: %s", type(exc).__name__)
        return failure(
            push_status="failed",
            detail="FCM access token could not be obtained.",
            last_error=f"fcm_token_error:{type(exc).__name__}",
            tokens_targeted=tokens_targeted,
        )

    transient_failures = 0
    auth_refreshed = False

    for row in pending_rows:
        token_id = str(row.get("id") or "")
        device_token = str(row.get("token") or "")
        if not token_id or not device_token:
            transient_failures += 1
            continue

        try:
            ok, invalidate = send_fn(
                project_id=project_id,
                device_token=device_token,
                access_token=access_token,
                title=payload.title,
                body=payload.message,
                data=_fcm_data(payload),
            )
        except _FcmAuthExpired:
            if auth_refreshed:
                transient_failures += 1
                continue
            auth_refreshed = True
            try:
                access_token = token_fn(service_account_info)
                ok, invalidate = send_fn(
                    project_id=project_id,
                    device_token=device_token,
                    access_token=access_token,
                    title=payload.title,
                    body=payload.message,
                    data=_fcm_data(payload),
                )
            except Exception as exc:
                logger.warning(
                    "FCM retry after token refresh failed: %s", type(exc).__name__
                )
                transient_failures += 1
                continue
        except Exception as exc:
            logger.warning("FCM send failed: %s", type(exc).__name__)
            transient_failures += 1
            continue

        if ok:
            delivered_ids.add(token_id)
        elif invalidate:
            try:
                client.table("user_device_tokens").update(
                    {"is_active": False}
                ).eq("id", token_id).execute()
                invalidated_ids.add(token_id)
            except Exception as exc:
                logger.warning(
                    "Unable to deactivate invalid FCM token: %s",
                    type(exc).__name__,
                )
                transient_failures += 1
        else:
            transient_failures += 1

    tokens_delivered = len(delivered_ids)
    tokens_invalidated = len(invalidated_ids)

    if transient_failures > 0:
        dispatch_status: Literal["sent", "failed"] = "failed"
        if tokens_delivered > 0 or tokens_invalidated > 0:
            push_status = "partial"
        else:
            push_status = "failed"
        last_error = f"{transient_failures} transient FCM failure(s)"
    elif tokens_delivered > 0:
        dispatch_status = "sent"
        push_status = "sent"
        last_error = None
    elif tokens_invalidated > 0:
        dispatch_status = "sent"
        push_status = "invalid_tokens"
        last_error = None
    else:
        # No usable token rows and nothing invalidated: keep retryable.
        dispatch_status = "failed"
        push_status = "failed"
        last_error = "no_usable_device_tokens"

    ledger_updated = finalize(
        status=dispatch_status,
        push_status=push_status,
        tokens_targeted=tokens_targeted,
        last_error=last_error,
    )

    detail = _success_detail(
        dispatch_status=dispatch_status,
        push_status=push_status,
        tokens_targeted=tokens_targeted,
        tokens_delivered=tokens_delivered,
        tokens_invalidated=tokens_invalidated,
        transient_failures=transient_failures,
    )

    return NotificationDispatchResponse(
        accepted=True,
        duplicate=False,
        retried=retried,
        in_app_saved=in_app_saved,
        push_dispatched=tokens_delivered > 0,
        fcm_configured=True,
        tokens_targeted=tokens_targeted,
        tokens_delivered=tokens_delivered,
        tokens_invalidated=tokens_invalidated,
        dispatch_status=dispatch_status,
        push_status=_safe_push_status(push_status),
        attempt_count=attempt_count,
        event_id=event_id,
        ledger_updated=ledger_updated,
        detail=_ledger_detail(detail, ledger_updated),
    )


def _supabase_client() -> Client:
    global _supabase_client_instance

    if _supabase_client_instance is None:
        if not settings.has_credentials:
            raise HTTPException(
                status_code=503, detail="Supabase credentials are not configured."
            )
        _supabase_client_instance = create_client(
            settings.supabase_url, settings.database_key
        )
    return _supabase_client_instance


def _claim_event(
    client: Client, payload: NotificationDispatchRequest
) -> dict[str, Any]:
    try:
        response = client.rpc(
            "claim_notification_dispatch_event",
            {
                "p_user_id": payload.user_id,
                "p_event_key": payload.event_key,
                "p_event_type": payload.type,
                "p_lease_seconds": settings.notification_dispatch_lease_seconds,
                "p_max_attempts": settings.notification_dispatch_max_attempts,
            },
        ).execute()
    except Exception as exc:
        logger.error(
            "Notification dispatch claim failed: %s", type(exc).__name__
        )
        raise HTTPException(
            status_code=503,
            detail="Notification dispatch ledger is unavailable.",
        ) from exc

    rows = getattr(response, "data", None) or []
    if not rows or not isinstance(rows[0], dict):
        raise HTTPException(
            status_code=503,
            detail="Notification dispatch ledger returned no claim result.",
        )
    return rows[0]


def _finalize_event(client: Client, **params: Any) -> bool:
    try:
        response = client.rpc(
            "finalize_notification_dispatch_event",
            {
                "p_event_id": params["event_id"],
                "p_claim_token": params["claim_token"],
                "p_status": params["status"],
                "p_in_app_saved": params["in_app_saved"],
                "p_push_status": params["push_status"],
                "p_tokens_targeted": params["tokens_targeted"],
                "p_tokens_delivered": params["tokens_delivered"],
                "p_tokens_invalidated": params["tokens_invalidated"],
                "p_delivered_token_ids": params["delivered_token_ids"],
                "p_invalidated_token_ids": params["invalidated_token_ids"],
                "p_last_error": params["last_error"],
                "p_retry_delay_seconds": params["retry_delay_seconds"],
            },
        ).execute()
    except Exception as exc:
        logger.error(
            "Notification dispatch finalize failed: %s", type(exc).__name__
        )
        return False

    rows = getattr(response, "data", None) or []
    if isinstance(rows, bool):
        return rows
    if isinstance(rows, dict):
        return bool(rows.get("updated"))
    if isinstance(rows, list) and rows:
        first = rows[0]
        if isinstance(first, bool):
            return first
        if isinstance(first, dict):
            return bool(first.get("updated"))
    return False


def _load_fcm_service_account() -> dict[str, Any] | None:
    raw = settings.fcm_service_account_json.strip()
    if not raw:
        return None

    try:
        if raw.startswith("{"):
            parsed = json.loads(raw)
        else:
            path = Path(raw)
            if not path.is_file():
                logger.error("FCM service-account file does not exist.")
                return None
            parsed = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        logger.error(
            "Unable to load FCM service account: %s", type(exc).__name__
        )
        return None

    if not isinstance(parsed, dict):
        logger.error("FCM service-account data is not a JSON object.")
        return None

    required_fields = (
        "type",
        "project_id",
        "private_key_id",
        "private_key",
        "client_email",
        "token_uri",
    )
    missing_fields = [
        field
        for field in required_fields
        if not isinstance(parsed.get(field), str) or not parsed[field].strip()
    ]
    if missing_fields:
        logger.error(
            "FCM service-account data is missing required fields: %s",
            ",".join(missing_fields),
        )
        return None

    if parsed["type"] != "service_account":
        logger.error("FCM service-account data has an unsupported type.")
        return None

    project_id = parsed["project_id"].strip()
    expected_project_id = settings.fcm_expected_project_id.strip()
    if expected_project_id and project_id != expected_project_id:
        logger.error(
            "FCM service-account project_id does not match the configured "
            "expected project_id."
        )
        return None

    return parsed


def _get_fcm_access_token(service_account_info: dict[str, Any]) -> str:
    credentials = service_account.Credentials.from_service_account_info(
        service_account_info,
        scopes=[_FCM_SCOPE],
    )
    credentials.refresh(Request())

    if not credentials.token:
        raise RuntimeError("FCM access token was not returned.")

    return str(credentials.token)


def _send_fcm_v1(
    *,
    project_id: str,
    device_token: str,
    access_token: str,
    title: str,
    body: str,
    data: dict[str, str],
) -> SendResult:
    url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
    payload = {
        "message": {
            "token": device_token,
            "notification": {"title": title, "body": body},
            "data": data,
            "android": {
                "priority": "high",
                "notification": {"channel_id": "urbanheat_alerts"},
            },
        }
    }
    response = httpx.post(
        url,
        headers={
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=10.0,
    )

    if response.status_code == 200:
        return True, False
    if response.status_code == 401:
        raise _FcmAuthExpired

    error_status, message, error_codes = _fcm_error_diagnostic(response)
    if "UNREGISTERED" in error_codes:
        return False, True

    logger.warning(
        "FCM send rejected: http_status=%s firebase_status=%s "
        "firebase_error_codes=%s message=%s",
        response.status_code,
        error_status or "-",
        ",".join(error_codes) or "-",
        message or "-",
    )
    return False, False


def _fcm_error_diagnostic(
    response: httpx.Response,
) -> tuple[str, str, list[str]]:
    try:
        error_body = response.json()
    except (TypeError, ValueError):
        error_body = {}

    if not isinstance(error_body, dict):
        return "", "", []

    error = error_body.get("error")
    if not isinstance(error, dict):
        return "", "", []

    error_status = str(error.get("status") or "")
    message = str(error.get("message") or "")
    error_codes: list[str] = []
    details = error.get("details")
    if isinstance(details, list):
        for detail in details:
            if not isinstance(detail, dict):
                continue
            error_code = detail.get("errorCode")
            if error_code:
                error_codes.append(str(error_code))

    return error_status, message[:512], error_codes


def _fcm_data(payload: NotificationDispatchRequest) -> dict[str, str]:
    data = {
        "event_key": payload.event_key,
        "notification_type": payload.type,
        "title": payload.title,
        "message": payload.message,
    }
    if payload.action_route:
        data["action_route"] = payload.action_route
    return data


def _duplicate_detail(
    status: str, attempt_count: int, max_attempts: int
) -> str:
    if status == "sent":
        return "Duplicate notification event skipped; it was already sent."
    if status == "processing":
        return "Notification event is already being processed."
    if status == "failed" and attempt_count >= max_attempts:
        return "Notification event retry limit reached."
    return "Notification event is not claimable yet; retry later."


def _success_detail(
    *,
    dispatch_status: str,
    push_status: str,
    tokens_targeted: int,
    tokens_delivered: int,
    tokens_invalidated: int,
    transient_failures: int,
) -> str:
    if dispatch_status == "sent":
        if push_status == "sent":
            return f"Notification delivered to {tokens_delivered} device(s)."
        if push_status == "invalid_tokens":
            return (
                "FCM rejected all targeted tokens; invalid tokens were "
                "deactivated."
            )
    if push_status == "partial":
        return (
            f"Partial delivery: {tokens_delivered}/{tokens_targeted} device(s) "
            f"succeeded, {tokens_invalidated} invalid token(s), "
            f"{transient_failures} transient failure(s)."
        )
    return f"Push failed for {tokens_targeted} targeted device(s)."


def _ledger_detail(detail: str, ledger_updated: bool) -> str:
    if ledger_updated:
        return detail
    return (
        f"{detail} The dispatch ledger could not be finalized; an automatic "
        "retry may resend this notification."
    )


def _is_duplicate_violation(error: Exception) -> bool:
    text = str(error).lower()
    code = str(getattr(error, "code", "") or "")
    return (
        code == "23505"
        or "23505" in text
        or "duplicate key" in text
        or "unique constraint" in text
    )


def _string_set(value: Any) -> set[str]:
    if not value:
        return set()
    return {str(item) for item in value if item}


def _optional_string(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value)
    return text or None


def _safe_int(value: Any) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def _safe_push_status(value: Any) -> str:
    allowed = {
        "pending",
        "skipped",
        "no_tokens",
        "not_configured",
        "sent",
        "partial",
        "failed",
        "invalid_tokens",
    }
    text = str(value or "pending")
    return text if text in allowed else "pending"
