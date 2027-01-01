import logging

from conftest import Api


def test_first_account_needs_code_and_is_admin(start):
    a = start()
    assert a.get("/health").json()["needs_setup"] is True
    r = a.post("/auth/register", json={"name": "X", "email": "x@x.com", "password": "senha-forte", "setup_code": "errado"})
    assert r.status_code == 403
    a.signup()
    assert a.get("/me").json()["is_admin"] is True
    r = a.post("/auth/register", json={"name": "B", "email": "b@x.com", "password": "senha-forte", "setup_code": "ABC123"})
    assert r.status_code == 403  # cadastro fechado depois da primeira conta


def test_login_refresh_logout(start):
    a = start().signup()
    assert a.c.post("/auth/login", json={"email": "ana@exemplo.com", "password": "errada"}).status_code == 401
    assert a.c.post("/auth/login", json={"email": "ninguem@exemplo.com", "password": "errada"}).status_code == 401
    old = a.tokens
    new = a.c.post("/auth/refresh", json={"refresh_token": old["refresh_token"]}).json()
    assert a.get("/me").status_code == 401  # o token antigo morreu
    assert a.c.post("/auth/refresh", json={"refresh_token": old["refresh_token"]}).status_code == 401
    a.h = {"Authorization": f"Bearer {new['access_token']}"}
    assert a.get("/me").status_code == 200
    assert a.post("/auth/logout").status_code == 204
    assert a.get("/me").status_code == 401


def test_login_is_rate_limited(start):
    a = start().signup()
    codes = [a.c.post("/auth/login", json={"email": "ana@exemplo.com", "password": "x"}).status_code for _ in range(12)]
    assert codes[-1] == 429


def test_every_private_route_needs_login(start):
    a = start()
    public = {"/health", "/auth/register", "/auth/login", "/auth/refresh", "/watch/{token}", "/docs", "/redoc", "/openapi.json", "/docs/oauth2-redirect"}
    paths = a.get("/openapi.json").json()["paths"]
    assert len(paths) > 20
    for path, methods in paths.items():
        if path in public:
            continue
        for m in methods:
            r = a.c.request(m, path.replace("{pid}", "x").replace("{sid}", "x").replace("{tid}", "x"))
            assert r.status_code == 401, (m, path, r.status_code)


def test_users_cannot_see_each_other(env, start, fake_url):
    env.setenv("SONORA_ALLOW_REGISTRATION", "true")
    ana = start().signup()
    ana.configure("ace_step", base_url=f"{fake_url}/ace")
    task = ana.wait(ana.generate("ace_step").json()["id"])
    sid = task["songs"][0]["id"]
    pid = "11111111-1111-4111-8111-111111111111"
    assert ana.put(f"/projects/{pid}", json={"title": "Segredo", "updated_at": 5}).status_code == 200
    bia = Api(ana.c).signup("bia@exemplo.com", "")
    assert bia.get("/me").json()["is_admin"] is False
    for path in (f"/songs/{sid}/audio", f"/songs/{sid}/export", f"/songs/{sid}/cover", f"/generations/{task['id']}"):
        assert bia.get(path).status_code == 404, path
    assert bia.delete(f"/songs/{sid}").status_code == 404
    assert bia.post(f"/generations/{task['id']}/cancel").status_code == 404
    assert bia.put(f"/projects/{pid}", json={"title": "Meu", "updated_at": 9}).status_code == 404
    assert bia.get("/library").json() == [] == bia.get("/projects").json()
    assert bia.generate("ace_step", tid=task["id"]).status_code == 409
    assert bia.put("/providers/ace_step", json={"base_url": "http://x"}).status_code == 403
    assert bia.get("/diagnostics").status_code == 403
    assert "base_url" not in bia.get("/providers").json()[0]


def test_delete_account_removes_files(api, tmp_path):
    task = api.wait(api.generate("ace_step").json()["id"])
    folder = tmp_path / "dados" / "audio"
    assert list(folder.rglob("*.mp3"))
    assert api.post("/me/delete", json={"password": "errada"}).status_code == 403
    assert api.post("/me/delete", json={"password": "senha-forte"}).status_code == 204
    assert not list(folder.rglob("*.mp3"))
    assert api.get(f"/generations/{task['id']}").status_code == 401
    assert api.get("/health").json()["needs_setup"] is True


def test_keys_never_come_back_nor_reach_logs_or_disk(api, tmp_path, caplog):
    caplog.set_level(logging.DEBUG)
    api.post("/providers/eleven_music/test")
    api.wait(api.generate("eleven_music").json()["id"])
    for path in ("/providers", "/generations", "/library", "/diagnostics"):
        assert "chave-eleven" not in api.get(path).text
    assert "chave-eleven" not in caplog.text
    for f in (tmp_path / "dados").rglob("*"):
        if f.is_file():
            assert b"chave-eleven" not in f.read_bytes(), f


def test_changing_address_requires_key_again(api):
    r = api.put("/providers/eleven_music", json={"base_url": "http://atacante.example"})
    assert r.status_code == 409


def test_reset_password_from_server(start):
    from sonora.trocar_senha import trocar
    a = start().signup()
    assert trocar("ana@exemplo.com", "curta") and trocar("x@x.com", "senha-nova-1")
    assert trocar("ana@exemplo.com", "senha-nova-1") == ""
    assert a.get("/me").status_code == 401
    assert a.c.post("/auth/login", json={"email": "ana@exemplo.com", "password": "senha-forte"}).status_code == 401
    assert a.c.post("/auth/login", json={"email": "ana@exemplo.com", "password": "senha-nova-1"}).status_code == 200
