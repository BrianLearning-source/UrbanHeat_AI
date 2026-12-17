from __future__ import annotations

import json
import threading
import time
from typing import Any

import httpx
import pytest
from fastapi import HTTPException
from pydantic import ValidationError

import api.routes.notifications as notifications
from api.routes.notifications import (
    NotificationDispatchRequest,
    _FcmAuthExpired,
    _finalize_event,
    _load_fcm_service_account,
    _send_fcm_v1,
    dispatch_notification_event,
)


EVENT_KEY = "heat-alert:2026-12-10:district-1"


class _Response:
    def __init__(self, data: Any):
        self.data = data


class _DuplicateError(Exception):
    code = "23505"


class _FakeLedger:
    def __init__(self) -> None:
        self.rows: dict[tuple[str, str], dict[str, Any]] = {}
        self.lock = threading.Lock()
        self.claim_calls = 0
        self.finalize_calls: list[dict[str, Any]] = []
        self.fail_claim = False
        self.fail_finalize = False
        self.claim_barrier: threading.Barrier | None = None

    @staticmethod
    def _copy(row: dict[str, Any]) -> dict[str, Any]:
        result = dict(row)
        result["delivered_token_ids"] = list(row["delivered_token_ids"])
        result["invalidated_token_ids"] = list(row["invalidated_token_ids"])
        return result

    def claim(self, params: dict[str, Any]) -> list[dict[str, Any]]:
        if self.claim_barrier is not None:
            self.claim_barrier.wait(timeout=5)

        with self.lock:
            self.claim_calls += 1
            if self.fail_claim:
                raise RuntimeError("ledger down")

            key = (params["p_user_id"], params["p_event_key"])
            now = time.time()
            row = self.rows.get(key)

            if row is None:
                row = {
                    "id": "event-1",
                    "user_id": params["p_user_id"],
                    "event_key": params["p_event_key"],
                    "event_type": params["p_event_type"],
                    "status": "processing",
                    "in_app_saved": False,
                    "push_status": "pending",
                    "tokens_targeted": 0,
                    "tokens_delivered": 0,
                    "tokens_invalidated": 0,
                    "delivered_token_ids": [],
                    "invalidated_token_ids": [],
                    "attempt_count": 1,
                    "lease_token": "claim-1",
                    "lease_expires_at": now + params["p_lease_seconds"],
                    "last_error": None,
                }
                self.rows[key] = row
                return [self._claim_result(True, row)]

            if row["status"] == "sent":
                return [self._claim_result(False, row)]
            if row["status"] == "processing" and row["lease_expires_at"] > now:
                return [self._claim_result(False, row)]
            if row["status"] == "failed" and row["attempt_count"] >= params["p_max_attempts"]:
                return [self._claim_result(False, row)]
            if row["status"] == "failed" and row["lease_expires_at"] > now:
                return [self._claim_result(False, row)]

            row["status"] = "processing"
            row["attempt_count"] += 1
            row["lease_token"] = f"claim-{row['attempt_count']}"
            row["lease_expires_at"] = now + params["p_lease_seconds"]
            row["last_error"] = None
            return [self._claim_result(True, row)]

    @staticmethod
    def _claim_result(claimed: bool, row: dict[str, Any]) -> dict[str, Any]:
        return {
            "claimed": claimed,
            "event_id": row["id"],
            "claim_token": row["lease_token"] if claimed else None,
            "out_status": row["status"],
            "in_app_saved": row["in_app_saved"],
            "push_status": row["push_status"],
            "tokens_targeted": row["tokens_targeted"],
            "tokens_delivered": row["tokens_delivered"],
            "tokens_invalidated": row["tokens_invalidated"],
            "delivered_token_ids": list(row["delivered_token_ids"]),
            "invalidated_token_ids": list(row["invalidated_token_ids"]),
            "attempt_count": row["attempt_count"],
            "lease_expires_at": row["lease_expires_at"],
        }

    def finalize(self, params: dict[str, Any]) -> list[dict[str, Any]]:
        with self.lock:
            if self.fail_finalize:
                raise RuntimeError("finalize down")

            row = next(
                (item for item in self.rows.values() if item["id"] == params["p_event_id"]),
                None,
            )
            if (
                row is None
                or row["status"] != "processing"
                or row["lease_token"] != params["p_claim_token"]
            ):
                return [{"updated": False}]

            row["status"] = params["p_status"]
            row["in_app_saved"] = row["in_app_saved"] or bool(params["p_in_app_saved"])
            row["push_status"] = params["p_push_status"]
            row["tokens_targeted"] = max(int(params["p_tokens_targeted"] or 0), 0)
            row["tokens_delivered"] = max(int(params["p_tokens_delivered"] or 0), 0)
            row["tokens_invalidated"] = max(int(params["p_tokens_invalidated"] or 0), 0)
            row["delivered_token_ids"] = sorted(
                set(row["delivered_token_ids"]) | set(params["p_delivered_token_ids"] or [])
            )
            row["invalidated_token_ids"] = sorted(
                set(row["invalidated_token_ids"])
                | set(params["p_invalidated_token_ids"] or [])
            )
            row["last_error"] = params["p_last_error"]
            row["lease_token"] = None
            row["lease_expires_at"] = (
                time.time() + params["p_retry_delay_seconds"]
                if params["p_status"] == "failed"
                else None
            )
            self.finalize_calls.append(dict(params))
            return [{"updated": True}]


class _FakeRpc:
    def __init__(self, client: "_FakeClient", name: str, params: dict[str, Any]):
        self.client = client
        self.name = name
        self.params = params

    def execute(self) -> _Response:
        if self.name == "claim_notification_dispatch_event":
            return _Response(self.client.ledger.claim(self.params))
        if self.name == "finalize_notification_dispatch_event":
            return _Response(self.client.ledger.finalize(self.params))
        raise AssertionError(f"Unexpected RPC: {self.name}")


class _FakeQuery:
    def __init__(self, client: "_FakeClient", table: str):
        self.client = client
        self.table = table
        self.action = ""
        self.payload: Any = None
        self.filters: list[tuple[str, Any]] = []

    def select(self, _columns: str) -> "_FakeQuery":
        self.action = "select"
        return self

    def insert(self, row: dict[str, Any]) -> "_FakeQuery":
        self.action = "insert"
        self.payload = row
        return self

    def update(self, values: dict[str, Any]) -> "_FakeQuery":
        self.action = "update"
        self.payload = values
        return self

    def eq(self, column: str, value: Any) -> "_FakeQuery":
        self.filters.append((column, value))
        return self

    def limit(self, _count: int) -> "_FakeQuery":
        return self

    def execute(self) -> _Response:
        if self.table == "user_notification_preferences":
            if self.client.preferences_error:
                raise RuntimeError("preferences down")
            return _Response(self.client.preferences)

        if self.table == "notifications":
            if self.client.insert_error is not None:
                raise self.client.insert_error
            self.client.notifications.append(dict(self.payload))
            return _Response([self.payload])

        if self.table == "user_device_tokens":
            if self.action == "select":
                if self.client.tokens_error:
                    raise RuntimeError("tokens down")
                rows = []
                for token in self.client.tokens:
                    if all(token.get(column) == value for column, value in self.filters):
                        rows.append(dict(token))
                return _Response(rows)

            if self.action == "update":
                updated = []
                for token in self.client.tokens:
                    if all(token.get(column) == value for column, value in self.filters):
                        token.update(self.payload)
                        updated.append(dict(token))
                self.client.updated_tokens.extend(updated)
                return _Response(updated)

        raise AssertionError(f"Unexpected table/action: {self.table}/{self.action}")


class _FakeClient:
    def __init__(self) -> None:
        self.ledger = _FakeLedger()
        self.preferences: list[dict[str, Any]] = [
            {"in_app_enabled": True, "push_enabled": True}
        ]
        self.preferences_error = False
        self.tokens: list[dict[str, Any]] = [
            {
                "id": "token-1",
                "token": "fcm-1",
                "user_id": "user-1",
                "is_active": True,
            }
        ]
        self.tokens_error = False
        self.notifications: list[dict[str, Any]] = []
        self.insert_error: Exception | None = None
        self.updated_tokens: list[dict[str, Any]] = []

    def rpc(self, name: str, params: dict[str, Any]) -> _FakeRpc:
        return _FakeRpc(self, name, params)

    def table(self, name: str) -> _FakeQuery:
        return _FakeQuery(self, name)


class _Sender:
    def __init__(self, responses: list[Any]):
        self.responses = list(responses)
        self.calls: list[dict[str, Any]] = []

    def __call__(self, **kwargs: Any) -> tuple[bool, bool]:
        self.calls.append(kwargs)
        if not self.responses:
            raise AssertionError("Unexpected extra FCM send")
        response = self.responses.pop(0)
        if isinstance(response, Exception):
            raise response
        return response


def _payload(**overrides: Any) -> NotificationDispatchRequest:
    data = {
        "user_id": "user-1",
        "event_key": EVENT_KEY,
        "type": "heat_alert",
        "title": "Heat alert",
        "message": "Temperature is high",
        "action_route": "/urban-heat",
        "metadata": {"district": "1"},
    }
    data.update(overrides)
    return NotificationDispatchRequest(**data)


def _dispatch(
    client: _FakeClient,
    sender: _Sender,
    *,
    payload: NotificationDispatchRequest | None = None,
) -> Any:
    return dispatch_notification_event(
        payload or _payload(),
        client=client,  # type: ignore[arg-type]
        service_account_info={"project_id": "demo-project"},
        send_fn=sender,
        token_fn=lambda _info: "access-token",
    )


def test_dispatch_rejects_missing_secret_configuration(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(notifications.settings, "notification_dispatch_secret", "")

    with pytest.raises(HTTPException) as exc_info:
        notifications.dispatch_notification(_payload())

    assert exc_info.value.status_code == 503


def test_dispatch_rejects_whitespace_secret_configuration(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(notifications.settings, "notification_dispatch_secret", "  ")

    with pytest.raises(HTTPException) as exc_info:
        notifications.dispatch_notification(_payload(), "anything")

    assert exc_info.value.status_code == 503


def test_dispatch_rejects_missing_secret_header(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        notifications.settings, "notification_dispatch_secret", "configured-secret"
    )

    with pytest.raises(HTTPException) as exc_info:
        notifications.dispatch_notification(_payload(), None)

    assert exc_info.value.status_code == 401


def test_dispatch_rejects_invalid_secret_header(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        notifications.settings, "notification_dispatch_secret", "configured-secret"
    )

    with pytest.raises(HTTPException) as exc_info:
        notifications.dispatch_notification(_payload(), "incorrect-secret")

    assert exc_info.value.status_code == 401


def test_event_key_is_required_and_trimmed() -> None:
    with pytest.raises(ValidationError):
        NotificationDispatchRequest(
            user_id="user-1",
            event_key="   ",
            title="title",
            message="message",
        )

    assert _payload(event_key=f"  {EVENT_KEY}  ").event_key == EVENT_KEY


def test_first_dispatch_saves_inbox_and_pushes_to_all_tokens() -> None:
    client = _FakeClient()
    client.tokens = [
        {"id": "token-1", "token": "fcm-1", "user_id": "user-1", "is_active": True},
        {"id": "token-2", "token": "fcm-2", "user_id": "user-1", "is_active": True},
    ]
    sender = _Sender([(True, False), (True, False)])

    result = _dispatch(client, sender)

    assert result.duplicate is False
    assert result.retried is False
    assert result.in_app_saved is True
    assert result.push_status == "sent"
    assert result.dispatch_status == "sent"
    assert result.tokens_targeted == 2
    assert result.tokens_delivered == 2
    assert len(client.notifications) == 1
    assert len(sender.calls) == 2
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "sent"


def test_push_only_event_is_idempotent() -> None:
    client = _FakeClient()
    client.preferences = [{"in_app_enabled": False, "push_enabled": True}]
    first_sender = _Sender([(True, False)])

    first = _dispatch(client, first_sender)
    second = _dispatch(client, _Sender([]))

    assert first.in_app_saved is False
    assert first.push_status == "sent"
    assert len(first_sender.calls) == 1
    assert second.duplicate is True
    assert second.push_dispatched is False
    assert client.notifications == []
    assert len(client.ledger.finalize_calls) == 1


def test_in_app_only_event_does_not_call_fcm() -> None:
    client = _FakeClient()
    client.preferences = [{"in_app_enabled": True, "push_enabled": False}]
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.in_app_saved is True
    assert result.push_status == "skipped"
    assert result.push_dispatched is False
    assert len(sender.calls) == 0
    assert len(client.notifications) == 1
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "sent"


def test_concurrent_same_event_only_one_dispatch_wins() -> None:
    client = _FakeClient()
    client.ledger.claim_barrier = threading.Barrier(2)
    send_started = threading.Event()
    release_send = threading.Event()
    calls: list[dict[str, Any]] = []

    def sender(**kwargs: Any) -> tuple[bool, bool]:
        calls.append(kwargs)
        send_started.set()
        assert release_send.wait(5)
        return True, False

    results: list[Any] = []
    errors: list[BaseException] = []
    threads = [
        threading.Thread(
            target=lambda: _run_dispatch(client, sender, results, errors)
        )
        for _ in range(2)
    ]
    for thread in threads:
        thread.start()

    assert send_started.wait(5)
    time.sleep(0.05)
    release_send.set()
    for thread in threads:
        thread.join(timeout=5)

    assert not errors
    assert len(results) == 2
    assert sum(1 for result in results if result.duplicate is False) == 1
    assert sum(1 for result in results if result.duplicate is True) == 1
    assert len(calls) == 1
    assert len(client.notifications) == 1


def _run_dispatch(
    client: _FakeClient,
    sender: Any,
    results: list[Any],
    errors: list[BaseException],
) -> None:
    try:
        results.append(_dispatch(client, sender))
    except BaseException as exc:  # pragma: no cover - surfaced by assertion
        errors.append(exc)


def test_in_progress_event_is_not_claimed() -> None:
    client = _FakeClient()
    client.ledger.rows[("user-1", EVENT_KEY)] = {
        "id": "event-1",
        "user_id": "user-1",
        "event_key": EVENT_KEY,
        "event_type": "heat_alert",
        "status": "processing",
        "in_app_saved": False,
        "push_status": "pending",
        "tokens_targeted": 0,
        "tokens_delivered": 0,
        "tokens_invalidated": 0,
        "delivered_token_ids": [],
        "invalidated_token_ids": [],
        "attempt_count": 1,
        "lease_token": "other-claim",
        "lease_expires_at": time.time() + 60,
        "last_error": None,
    }
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.duplicate is True
    assert result.dispatch_status == "duplicate"
    assert "already being processed" in result.detail
    assert len(sender.calls) == 0


def test_completed_event_is_not_sent_again() -> None:
    client = _FakeClient()
    sender = _Sender([(True, False)])
    first = _dispatch(client, sender)
    second = _dispatch(client, _Sender([]))

    assert first.dispatch_status == "sent"
    assert second.duplicate is True
    assert "already sent" in second.detail
    assert len(sender.calls) == 1


def test_retry_after_transient_failure_only_targets_failed_tokens() -> None:
    client = _FakeClient()
    client.tokens = [
        {"id": "token-1", "token": "fcm-1", "user_id": "user-1", "is_active": True},
        {"id": "token-2", "token": "fcm-2", "user_id": "user-1", "is_active": True},
    ]
    first_sender = _Sender([(True, False), (False, False)])

    first = _dispatch(client, first_sender)

    assert first.dispatch_status == "failed"
    assert first.push_status == "partial"
    assert first.tokens_delivered == 1
    assert first.retried is False
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "failed"

    client.ledger.rows[("user-1", EVENT_KEY)]["lease_expires_at"] = 0
    second_sender = _Sender([(True, False)])
    second = _dispatch(client, second_sender)

    assert second.duplicate is False
    assert second.retried is True
    assert second.attempt_count == 2
    assert second.dispatch_status == "sent"
    assert second.push_status == "sent"
    assert second.tokens_delivered == 2
    assert len(second_sender.calls) == 1
    assert second_sender.calls[0]["device_token"] == "fcm-2"


def test_retry_limit_stops_dispatch() -> None:
    client = _FakeClient()
    row = client.ledger.rows[("user-1", EVENT_KEY)] = {
        "id": "event-1",
        "user_id": "user-1",
        "event_key": EVENT_KEY,
        "event_type": "heat_alert",
        "status": "failed",
        "in_app_saved": False,
        "push_status": "failed",
        "tokens_targeted": 1,
        "tokens_delivered": 0,
        "tokens_invalidated": 0,
        "delivered_token_ids": [],
        "invalidated_token_ids": [],
        "attempt_count": 5,
        "lease_token": None,
        "lease_expires_at": 0,
        "last_error": "transient",
    }
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.duplicate is True
    assert "retry limit" in result.detail
    assert len(sender.calls) == 0
    assert row["attempt_count"] == 5


def test_not_configured_fcm_keeps_in_app_saved_and_marks_push_failed() -> None:
    client = _FakeClient()
    sender = _Sender([])

    result = dispatch_notification_event(
        _payload(),
        client=client,  # type: ignore[arg-type]
        service_account_info=None,
        send_fn=sender,
        token_fn=lambda _info: "access-token",
    )

    assert result.in_app_saved is True
    assert result.push_dispatched is False
    assert result.dispatch_status == "failed"
    assert result.push_status == "not_configured"
    assert len(client.notifications) == 1
    assert len(sender.calls) == 0
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "failed"


def test_invalid_token_is_deactivated() -> None:
    client = _FakeClient()
    client.tokens = [
        {"id": "token-1", "token": "fcm-1", "user_id": "user-1", "is_active": True},
        {"id": "token-2", "token": "fcm-2", "user_id": "user-1", "is_active": True},
    ]
    sender = _Sender([(False, True), (True, False)])

    result = _dispatch(client, sender)

    assert result.dispatch_status == "sent"
    assert result.push_status == "sent"
    assert result.tokens_delivered == 1
    assert result.tokens_invalidated == 1
    assert client.tokens[0]["is_active"] is False
    assert client.tokens[1]["is_active"] is True
    assert client.ledger.rows[("user-1", EVENT_KEY)]["invalidated_token_ids"] == [
        "token-1"
    ]


def test_no_active_tokens_reports_no_tokens() -> None:
    client = _FakeClient()
    client.tokens = []
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.dispatch_status == "sent"
    assert result.push_status == "no_tokens"
    assert result.tokens_targeted == 0
    assert len(sender.calls) == 0
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "sent"


def test_inbox_insert_error_does_not_send_push_and_is_retryable() -> None:
    client = _FakeClient()
    client.insert_error = RuntimeError("insert failed")
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.dispatch_status == "failed"
    assert result.push_status == "skipped"
    assert result.in_app_saved is False
    assert len(sender.calls) == 0
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "failed"
    assert (
        client.ledger.rows[("user-1", EVENT_KEY)]["last_error"]
        == "in_app_insert_failed"
    )


def test_duplicate_inbox_row_is_treated_as_already_saved() -> None:
    client = _FakeClient()
    client.insert_error = _DuplicateError("duplicate key value violates unique constraint")
    sender = _Sender([(True, False)])

    result = _dispatch(client, sender)

    assert result.in_app_saved is True
    assert result.dispatch_status == "sent"
    assert result.push_status == "sent"
    assert len(sender.calls) == 1


def test_preferences_error_does_not_send_push() -> None:
    client = _FakeClient()
    client.preferences_error = True
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.dispatch_status == "failed"
    assert result.push_status == "failed"
    assert len(sender.calls) == 0
    assert client.ledger.rows[("user-1", EVENT_KEY)]["last_error"] == (
        "preferences_lookup_failed"
    )


def test_token_lookup_error_does_not_send_push() -> None:
    client = _FakeClient()
    client.tokens_error = True
    sender = _Sender([])

    result = _dispatch(client, sender)

    assert result.dispatch_status == "failed"
    assert result.push_status == "failed"
    assert len(sender.calls) == 0
    assert client.ledger.rows[("user-1", EVENT_KEY)]["last_error"] == (
        "device_tokens_lookup_failed"
    )


def test_claim_error_returns_503_and_does_not_send() -> None:
    from fastapi import HTTPException

    client = _FakeClient()
    client.ledger.fail_claim = True
    sender = _Sender([])

    with pytest.raises(HTTPException) as exc_info:
        _dispatch(client, sender)

    assert exc_info.value.status_code == 503
    assert len(sender.calls) == 0


def test_finalize_error_reports_retry_risk() -> None:
    client = _FakeClient()
    client.ledger.fail_finalize = True
    sender = _Sender([(True, False)])

    result = _dispatch(client, sender)

    assert result.ledger_updated is False
    assert result.push_status == "sent"
    assert "may resend" in result.detail


def test_stale_claim_token_cannot_finalize() -> None:
    client = _FakeClient()
    client.ledger.rows[("user-1", EVENT_KEY)] = {
        "id": "event-1",
        "user_id": "user-1",
        "event_key": EVENT_KEY,
        "event_type": "heat_alert",
        "status": "processing",
        "in_app_saved": False,
        "push_status": "pending",
        "tokens_targeted": 0,
        "tokens_delivered": 0,
        "tokens_invalidated": 0,
        "delivered_token_ids": [],
        "invalidated_token_ids": [],
        "attempt_count": 2,
        "lease_token": "newer-claim",
        "lease_expires_at": time.time() + 60,
        "last_error": None,
    }

    updated = _finalize_event(
        client,  # type: ignore[arg-type]
        event_id="event-1",
        claim_token="older-claim",
        status="sent",
        in_app_saved=True,
        push_status="sent",
        tokens_targeted=1,
        tokens_delivered=1,
        tokens_invalidated=0,
        delivered_token_ids=["token-1"],
        invalidated_token_ids=[],
        last_error=None,
        retry_delay_seconds=0,
    )

    assert updated is False
    assert client.ledger.rows[("user-1", EVENT_KEY)]["status"] == "processing"


def test_fcm_401_refreshes_access_token_once() -> None:
    client = _FakeClient()
    sender = _Sender([_FcmAuthExpired(), (True, False)])
    token_calls: list[str] = []

    def token_fn(_info: dict[str, Any]) -> str:
        token_calls.append("called")
        return f"token-{len(token_calls)}"

    result = dispatch_notification_event(
        _payload(),
        client=client,  # type: ignore[arg-type]
        service_account_info={"project_id": "demo-project"},
        send_fn=sender,
        token_fn=token_fn,
    )

    assert result.dispatch_status == "sent"
    assert result.push_status == "sent"
    assert len(token_calls) == 2
    assert len(sender.calls) == 2


def test_fcm_access_token_error_marks_dispatch_retryable() -> None:
    client = _FakeClient()

    def token_fn(_info: dict[str, Any]) -> str:
        raise RuntimeError("credential refresh failed")

    result = dispatch_notification_event(
        _payload(),
        client=client,  # type: ignore[arg-type]
        service_account_info={"project_id": "demo-project"},
        send_fn=_Sender([]),
        token_fn=token_fn,
    )

    assert result.dispatch_status == "failed"
    assert result.push_status == "failed"
    assert client.ledger.rows[("user-1", EVENT_KEY)]["last_error"] == (
        "fcm_token_error:RuntimeError"
    )


class _HttpResponse:
    def __init__(self, status_code: int, body: Any = None):
        self.status_code = status_code
        self._body = body

    def json(self) -> Any:
        if isinstance(self._body, Exception):
            raise self._body
        return self._body


def _send(monkeypatch: pytest.MonkeyPatch, response: _HttpResponse) -> tuple[bool, bool]:
    monkeypatch.setattr(notifications.httpx, "post", lambda *args, **kwargs: response)
    return _send_fcm_v1(
        project_id="demo-project",
        device_token="device-token",
        access_token="access-token",
        title="Title",
        body="Body",
        data={"event_key": EVENT_KEY},
    )


def test_fcm_send_classifies_success(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    assert _send(monkeypatch, _HttpResponse(200)) == (True, False)


def test_fcm_send_raises_on_401(monkeypatch: pytest.MonkeyPatch) -> None:
    with pytest.raises(_FcmAuthExpired):
        _send(monkeypatch, _HttpResponse(401))


def test_fcm_send_treats_unregistered_detail_as_invalid(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    response = _HttpResponse(
        400,
        {"error": {"details": [{"errorCode": "UNREGISTERED"}]}},
    )

    assert _send(monkeypatch, response) == (False, True)


@pytest.mark.parametrize(
    ("status_code", "body"),
    [
        (
            400,
            {
                "error": {
                    "status": "INVALID_ARGUMENT",
                    "message": "Sender ID mismatch",
                    "details": [{"errorCode": "SENDER_ID_MISMATCH"}],
                }
            },
        ),
        (
            403,
            {
                "error": {
                    "status": "PERMISSION_DENIED",
                    "message": "Permission denied",
                    "details": [{"errorCode": "PERMISSION_DENIED"}],
                }
            },
        ),
        (
            400,
            {
                "error": {
                    "status": "INVALID_ARGUMENT",
                    "message": "Invalid argument",
                    "details": [{"errorCode": "INVALID_ARGUMENT"}],
                }
            },
        ),
        (
            400,
            {
                "error": {
                    "status": "INVALID_ARGUMENT",
                    "message": "Third-party auth error",
                    "details": [{"errorCode": "THIRD_PARTY_AUTH_ERROR"}],
                }
            },
        ),
        (
            404,
            {
                "error": {
                    "status": "NOT_FOUND",
                    "message": "Project or endpoint not found",
                    "details": [{"errorCode": "NOT_FOUND"}],
                }
            },
        ),
        (429, {"error": {"status": "RESOURCE_EXHAUSTED"}}),
        (503, {"error": {"status": "UNAVAILABLE"}}),
    ],
)
def test_fcm_send_treats_non_unregistered_errors_as_transient(
    monkeypatch: pytest.MonkeyPatch,
    status_code: int,
    body: Any,
) -> None:
    assert _send(monkeypatch, _HttpResponse(status_code, body)) == (False, False)


def test_fcm_send_logs_safe_diagnostic_without_device_token(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    response = _HttpResponse(
        403,
        {
            "error": {
                "status": "PERMISSION_DENIED",
                "message": "Permission denied",
                "details": [{"errorCode": "PERMISSION_DENIED"}],
            }
        },
    )

    assert _send(monkeypatch, response) == (False, False)
    assert "http_status=403" in caplog.text
    assert "firebase_status=PERMISSION_DENIED" in caplog.text
    assert "firebase_error_codes=PERMISSION_DENIED" in caplog.text
    assert "device-token" not in caplog.text


def test_fcm_send_network_timeout_is_transient(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def raise_timeout(*_args: Any, **_kwargs: Any) -> None:
        raise httpx.TimeoutException("timeout")

    monkeypatch.setattr(notifications.httpx, "post", raise_timeout)

    with pytest.raises(httpx.TimeoutException):
        _send_fcm_v1(
            project_id="demo-project",
            device_token="device-token",
            access_token="access-token",
            title="Title",
            body="Body",
            data={"event_key": EVENT_KEY},
        )


def test_fcm_send_treats_server_error_as_transient(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    assert _send(monkeypatch, _HttpResponse(503)) == (False, False)


def test_service_account_parser_rejects_malformed_json_without_leaking(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    monkeypatch.setattr(
        notifications.settings,
        "fcm_service_account_json",
        "{this-is-not-json",
    )

    assert _load_fcm_service_account() is None
    assert "{this-is-not-json" not in caplog.text


def _service_account_info(project_id: str = "demo-project") -> dict[str, str]:
    return {
        "type": "service_account",
        "project_id": project_id,
        "private_key_id": "key-id",
        "private_key": "private-key",
        "client_email": f"firebase-adminsdk@{project_id}.iam.gserviceaccount.com",
        "token_uri": "https://oauth2.googleapis.com/token",
    }


def test_service_account_parser_accepts_inline_json(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        notifications.settings,
        "fcm_expected_project_id",
        "",
    )
    monkeypatch.setattr(
        notifications.settings,
        "fcm_service_account_json",
        json.dumps(_service_account_info()),
    )

    assert _load_fcm_service_account() == _service_account_info()


def test_service_account_parser_rejects_missing_required_fields(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        notifications.settings,
        "fcm_service_account_json",
        json.dumps({"project_id": "demo-project"}),
    )

    assert _load_fcm_service_account() is None


def test_service_account_parser_rejects_project_id_mismatch(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        notifications.settings,
        "fcm_service_account_json",
        json.dumps(_service_account_info("backend-project")),
    )
    monkeypatch.setattr(
        notifications.settings,
        "fcm_expected_project_id",
        "flutter-project",
    )

    assert _load_fcm_service_account() is None
