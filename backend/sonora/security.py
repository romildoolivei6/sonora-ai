import hashlib
import ipaddress
import secrets
import time
from collections import defaultdict, deque

from argon2 import PasswordHasher
from argon2.exceptions import Argon2Error
from cryptography.fernet import Fernet, InvalidToken
from fastapi import Depends, HTTPException, Request
from sqlalchemy import delete, select

from .config import settings
from .db import Login, User, now_ms, session

_ph = PasswordHasher()
# Usado quando o e-mail não existe, para o tempo de resposta não revelar isso.
_DUMMY = _ph.hash(secrets.token_hex(8))
ACCESS_MS = 60 * 60 * 1000
REFRESH_MS = 60 * 24 * 60 * 60 * 1000


def hash_password(p: str) -> str:
    return _ph.hash(p)


def check_password(hashed: str | None, p: str) -> bool:
    try:
        return _ph.verify(hashed or _DUMMY, p) and hashed is not None
    except Argon2Error:
        return False


def digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def encrypt(value: str) -> str:
    return Fernet(settings().fernet_key).encrypt(value.encode()).decode() if value else ""


def decrypt(value: str) -> str:
    if not value:
        return ""
    try:
        return Fernet(settings().fernet_key).decrypt(value.encode()).decode()
    except InvalidToken:
        return ""


def _fresh() -> tuple[str, str, dict]:
    access, refresh, now = secrets.token_urlsafe(32), secrets.token_urlsafe(32), now_ms()
    return access, refresh, {"access_hash": digest(access), "access_exp": now + ACCESS_MS,
                             "refresh_hash": digest(refresh), "refresh_exp": now + REFRESH_MS}


def _tokens(user: User, access: str, refresh: str) -> dict:
    return {"access_token": access, "refresh_token": refresh, "expires_in": ACCESS_MS // 1000,
            "user": {"id": user.id, "name": user.name, "email": user.email, "is_admin": user.is_admin}}


def open_login(user: User) -> dict:
    access, refresh, fields = _fresh()
    with session() as s:
        s.execute(delete(Login).where(Login.refresh_exp < now_ms()))
        s.add(Login(user_id=user.id, **fields))
    return _tokens(user, access, refresh)


def renew_login(refresh_token: str) -> dict:
    """Troca o par de tokens; o antigo deixa de valer."""
    with session() as s:
        row = s.scalar(select(Login).where(Login.refresh_hash == digest(refresh_token)))
        if not row or row.refresh_exp < now_ms():
            raise HTTPException(401, "Sessão expirada. Entre novamente.")
        access, refresh, fields = _fresh()
        for k, v in fields.items():
            setattr(row, k, v)
        return _tokens(s.get(User, row.user_id), access, refresh)


def bearer(request: Request) -> str:
    scheme, _, token = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise HTTPException(401, "Entre na sua conta para continuar.")
    return token


class RateLimiter:
    """Janela deslizante em memória. O servidor roda em um único processo."""

    def __init__(self):
        self.hits: dict[str, deque] = defaultdict(deque)

    def check(self, key: str, limit: int, seconds: int) -> None:
        now = time.monotonic()
        q = self.hits[key]
        while q and q[0] < now - seconds:
            q.popleft()
        if len(q) >= limit:
            wait = int(q[0] + seconds - now) + 1
            raise HTTPException(429, f"Muitas solicitações. Tente de novo em {wait} s.", headers={"Retry-After": str(wait)})
        q.append(now)
        if len(self.hits) > 5000:
            for k in [k for k, v in self.hits.items() if not v or v[-1] < now - 3600]:
                del self.hits[k]


limiter = RateLimiter()


def client_ip(request: Request) -> str:
    if settings().trust_proxy and (fwd := request.headers.get("x-forwarded-for")):
        last = fwd.split(",")[-1].strip()
        try:
            return str(ipaddress.ip_address(last))
        except ValueError:
            pass
    return request.client.host if request.client else "?"


def current_user(request: Request, token: str = Depends(bearer)) -> User:
    with session() as s:
        row = s.scalar(select(Login).where(Login.access_hash == digest(token)))
        if not row or row.access_exp < now_ms():
            raise HTTPException(401, "Sessão expirada.")
        user = s.get(User, row.user_id)
    limiter.check(f"user:{user.id}", settings().requests_per_minute, 60)
    return user


def admin_user(user: User = Depends(current_user)) -> User:
    if not user.is_admin:
        raise HTTPException(403, "Só o administrador do servidor pode fazer isso.")
    return user
