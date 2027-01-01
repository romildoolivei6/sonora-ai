"""Troca a senha de uma conta. Uso, no computador do servidor:

docker compose exec sonora python -m sonora.trocar_senha pessoa@exemplo.com
"""
import getpass
import sys

from sqlalchemy import delete, select

from .db import Login, User, session
from .security import hash_password


def trocar(email: str, senha: str) -> str:
    if len(senha) < 8:
        return "A senha precisa ter pelo menos 8 caracteres."
    with session() as s:
        user = s.scalar(select(User).where(User.email == email.strip().lower()))
        if not user:
            return "Não existe conta com este e-mail."
        user.password_hash = hash_password(senha)
        s.execute(delete(Login).where(Login.user_id == user.id))
    return ""


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    erro = trocar(sys.argv[1], getpass.getpass("Nova senha: "))
    print(erro or "Senha trocada. Os aparelhos conectados precisam entrar de novo.")
    sys.exit(bool(erro))
