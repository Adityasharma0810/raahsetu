"""In-memory session that actually evaluates queries on the assistant tables.

``FakeSession`` returns canned rows, which cannot express "this user's pending
action". This subclass stores the three assistant tables in lists and
interprets the simple WHERE / ORDER BY / LIMIT clauses the service uses, so
tests exercise the real filtering (ownership, status, expiry) instead of
mocked answers. Domain tables still use FakeSession's canned behaviour.
"""

from datetime import datetime, timezone
from uuid import uuid4

from sqlalchemy.sql import operators as ops
from sqlalchemy.sql.elements import BinaryExpression, BooleanClauseList

from app.models.assistant import AssistantAudit, AssistantPendingAction, AssistantSession
from fakes import FakeSession, ScalarResult

TABLES = {
    "assistant_sessions": AssistantSession,
    "assistant_pending_actions": AssistantPendingAction,
    "assistant_audit": AssistantAudit,
}
_OPS = {
    ops.eq: lambda a, b: a == b,
    ops.ne: lambda a, b: a != b,
    ops.ge: lambda a, b: a >= b,
    ops.gt: lambda a, b: a > b,
    ops.le: lambda a, b: a <= b,
    ops.lt: lambda a, b: a < b,
    ops.in_op: lambda a, b: a in b,
}


def _matches(row, clause) -> bool:
    if isinstance(clause, BooleanClauseList):
        results = [_matches(row, c) for c in clause.clauses]
        return all(results) if clause.operator is ops.and_ else any(results)
    if isinstance(clause, BinaryExpression):
        left = getattr(row, clause.left.key)
        right = clause.right.value
        return _OPS[clause.operator](left, right)
    raise NotImplementedError(f"unsupported clause: {clause!r}")


class AssistantFakeSession(FakeSession):
    def __init__(self):
        super().__init__()
        self.store: dict[str, list] = {name: [] for name in TABLES}

    # -- helpers for tests -------------------------------------------------
    def rows_of(self, model):
        return self.store[model.__tablename__]

    def audit_events(self) -> list[str]:
        return [r.event for r in self.store["assistant_audit"]]

    # -- session API -------------------------------------------------------
    def add(self, row):
        name = getattr(type(row), "__tablename__", None)
        if name not in TABLES:
            return super().add(row)
        now = datetime.now(timezone.utc)
        if name != "assistant_audit" and getattr(row, "id", None) is None:
            row.id = uuid4()
        if getattr(row, "created_at", None) is None:
            row.created_at = now
        if name == "assistant_audit" and row.detail is None:
            row.detail = {}
        self.store[name].append(row)

    def _assistant_rows(self, statement):
        table = self._table(statement)
        if table not in TABLES:
            return None
        rows = [r for r in self.store[table] if statement.whereclause is None or _matches(r, statement.whereclause)]
        for ob in reversed(list(statement._order_by_clauses)):
            key = ob.element.key
            rows.sort(key=lambda r: getattr(r, key), reverse=ob.modifier is ops.desc_op)
        limit = statement._limit
        return rows[:limit] if limit else rows

    def scalar(self, statement):
        if str(statement).lstrip().upper().startswith("SELECT COUNT("):
            return len(self._assistant_rows(statement) or [])
        rows = self._assistant_rows(statement)
        if rows is None:
            return super().scalar(statement)
        return rows[0] if rows else None

    def scalars(self, statement):
        rows = self._assistant_rows(statement)
        return ScalarResult(rows) if rows is not None else super().scalars(statement)
