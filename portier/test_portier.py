"""Tests du portier. Lancement : pytest -q portier/test_portier.py

Un faux « pont » remplace Playwright MCP : il renvoie une liste d'outils
contenant l'outil dangereux, pour vérifier que le portier le retire.
"""

import asyncio
import base64
import hashlib
import json
import secrets
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest
from starlette.applications import Starlette
from starlette.responses import JSONResponse, Response
from starlette.routing import Route
from starlette.testclient import TestClient

import portier

UTILISATEUR, MOT_DE_PASSE = "moi", "Tartine-Velo-Nuage-42"
RETOUR = "https://claude.ai/api/mcp/auth_callback"
OUTILS = [{"name": "browser_navigate"}, {"name": "browser_run_code_unsafe"}, {"name": "browser_click"}]

recu_par_le_pont = []
# Adresse de l'onglet en cours, renvoyée par le faux pont à « browser_tabs ».
onglet = {"url": "https://espace-client.edf.fr/sso/XUI/#login"}


async def faux_pont(request):
    corps = await request.body()
    recu_par_le_pont.append({"methode": request.method, "corps": corps, "entetes": dict(request.headers)})
    if request.method == "DELETE":
        return Response("", status_code=200)
    if request.method != "POST":
        return Response("", status_code=405)
    message = json.loads(corps)
    entetes = {"mcp-session-id": "session-1"}
    params = message.get("params") or {}
    if message.get("method") == "tools/call" and params.get("name") == "browser_tabs":
        texte = (f"### Result\n- 0: [Accueil](https://start.duckduckgo.com/)\n"
                 f"- 1: (current) [Connexion (espace client)]({onglet['url']})")
        resultat = {"jsonrpc": "2.0", "id": message["id"], "result": {"content": [{"type": "text", "text": texte}]}}
        return Response(f"event: message\ndata: {json.dumps(resultat)}\n\n", media_type="text/event-stream",
                        headers=entetes)
    if message.get("method") == "tools/call":
        arguments = params.get("arguments") or {}
        if params.get("name") == "browser_navigate" and arguments.get("url", "").endswith(".pdf"):
            return erreur_d_outil(message, entetes, "### Error\nError: page.goto: Download is starting\n"
                                  "Call log:\n  - navigating to \"https://banque.example/releve.pdf\"")
        if params.get("name") == "browser_snapshot" and onglet.get("chrome_muet"):
            return erreur_d_outil(message, entetes, "### Error\nError: browserType.connectOverCDP: Timeout "
                                  "30000ms exceeded.\nCall log:\n  - retrieving websocket url from "
                                  "http://127.0.0.1:9222")
        if params.get("name") == "browser_wait_for":
            await asyncio.sleep(arguments.get("time", 0))
    if message.get("method") == "tools/list":
        resultat = {"jsonrpc": "2.0", "id": message["id"], "result": {"tools": OUTILS}}
        if message.get("params", {}).get("format") == "sse":
            return Response(f"event: message\ndata: {json.dumps(resultat)}\n\n",
                            media_type="text/event-stream", headers=entetes)
        return JSONResponse(resultat, headers=entetes)
    return JSONResponse({"jsonrpc": "2.0", "id": message.get("id"), "result": {"recu": message.get("method")}},
                        headers=entetes)


def erreur_d_outil(message, entetes, texte):
    resultat = {"jsonrpc": "2.0", "id": message["id"],
                "result": {"content": [{"type": "text", "text": texte}], "isError": True}}
    return Response(f"event: message\ndata: {json.dumps(resultat)}\n\n", media_type="text/event-stream",
                    headers=entetes)


PONT = Starlette(routes=[Route("/mcp", faux_pont, methods=["GET", "POST", "DELETE"])])


@pytest.fixture
def client(tmp_path):
    recu_par_le_pont.clear()
    onglet.clear()
    onglet["url"] = "https://espace-client.edf.fr/sso/XUI/#login"
    secrets_dir = tmp_path / "secrets"
    secrets_dir.mkdir()
    (secrets_dir / "secrets.env").write_text(
        "# commentaire\nEDF_MOT_DE_PASSE=vrai-mot-de-passe\nSANS_SITE=valeur\n", encoding="utf-8")
    (secrets_dir / "sites.env").write_text("EDF_MOT_DE_PASSE=edf.fr\n", encoding="utf-8")
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, str(tmp_path / "base.sqlite3"), "http://pont/mcp",
                            transport=httpx.ASGITransport(app=PONT), http_local=True, attente_echec=0,
                            dossier_secrets=str(secrets_dir))
    with TestClient(app, base_url="http://nas.test") as c:
        yield c


def pkce():
    verificateur = secrets.token_urlsafe(48)
    defi = base64.urlsafe_b64encode(hashlib.sha256(verificateur.encode()).digest()).rstrip(b"=").decode()
    return verificateur, defi


def enregistrer(client):
    r = client.post("/oauth/enregistrer/", json={"client_name": "Claude", "redirect_uris": [RETOUR]})
    assert r.status_code == 201
    return r.json()["client_id"]


def parametres(client_id, defi):
    return {"client_id": client_id, "redirect_uri": RETOUR, "response_type": "code", "state": "etat42",
            "code_challenge": defi, "code_challenge_method": "S256", "scope": "chrome"}


def obtenir_jetons(client):
    client_id = enregistrer(client)
    verificateur, defi = pkce()
    r = client.post("/oauth/autoriser/", data={**parametres(client_id, defi), "decision": "autoriser",
                                                "identifiant": UTILISATEUR, "mot_de_passe": MOT_DE_PASSE},
                    follow_redirects=False)
    assert r.status_code == 303
    retour = parse_qs(urlsplit(r.headers["location"]).query)
    assert retour["state"] == ["etat42"]
    r = client.post("/oauth/jeton/", data={"grant_type": "authorization_code", "code": retour["code"][0],
                                           "client_id": client_id, "redirect_uri": RETOUR,
                                           "code_verifier": verificateur})
    assert r.status_code == 200, r.text
    return client_id, r.json()


def appel(client, jeton, message, **entetes):
    return client.post("/mcp", json=message, headers={
        "Authorization": f"Bearer {jeton}", "Accept": "application/json, text/event-stream", **entetes})


# --------------------------------------------------------------------------- découverte et enregistrement

def test_metadonnees(client):
    r = client.get("/.well-known/oauth-protected-resource/mcp", headers={"Host": "mcp-chrome.exemple.fr"})
    assert r.json()["resource"] == "http://mcp-chrome.exemple.fr/mcp"
    r = client.get("/.well-known/oauth-authorization-server")
    assert r.json()["code_challenge_methods_supported"] == ["S256"]


def test_nom_de_domaine_transmis_par_le_proxy(client):
    r = client.get("/.well-known/oauth-protected-resource", headers={"X-Forwarded-Host": "mcp-chrome.exemple.fr"})
    assert r.json()["authorization_servers"] == ["http://mcp-chrome.exemple.fr"]


def test_https_force_hors_tests(tmp_path):
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, str(tmp_path / "b.sqlite3"), "http://pont/mcp")
    with TestClient(app) as c:
        r = c.get("/.well-known/oauth-protected-resource", headers={"Host": "mcp-chrome.exemple.fr"})
        assert r.json()["resource"] == "https://mcp-chrome.exemple.fr/mcp"


def test_enregistrement_refuse_une_adresse_de_retour_etrangere(client):
    r = client.post("/oauth/enregistrer/", json={"redirect_uris": ["https://pirate.example/api/mcp/auth_callback"]})
    assert r.status_code == 400


# --------------------------------------------------------------------------- page d'autorisation

def test_page_autoriser_affiche_le_formulaire(client):
    client_id = enregistrer(client)
    r = client.get("/oauth/autoriser/", params=parametres(client_id, pkce()[1]))
    assert r.status_code == 200
    assert "Autoriser Claude à piloter le Chrome du NAS" in r.text
    assert r.headers["x-frame-options"] == "DENY"


def test_mauvais_mot_de_passe_refuse(client):
    client_id = enregistrer(client)
    r = client.post("/oauth/autoriser/", data={**parametres(client_id, pkce()[1]), "decision": "autoriser",
                                                "identifiant": UTILISATEUR, "mot_de_passe": "faux-mot-de-passe"},
                    follow_redirects=False)
    assert r.status_code == 401
    assert "incorrect" in r.text


def test_verrouillage_apres_cinq_essais(client):
    client_id = enregistrer(client)
    params = {**parametres(client_id, pkce()[1]), "decision": "autoriser", "identifiant": UTILISATEUR}
    for _ in range(5):
        client.post("/oauth/autoriser/", data={**params, "mot_de_passe": "mauvais"}, follow_redirects=False)
    # Même le bon mot de passe est refusé pendant le verrouillage.
    r = client.post("/oauth/autoriser/", data={**params, "mot_de_passe": MOT_DE_PASSE}, follow_redirects=False)
    assert r.status_code == 429
    assert "verrouillé" in r.text


def test_refuser_renvoie_access_denied(client):
    client_id = enregistrer(client)
    r = client.post("/oauth/autoriser/", data={**parametres(client_id, pkce()[1]), "decision": "refuser"},
                    follow_redirects=False)
    assert "error=access_denied" in r.headers["location"]


def test_pkce_obligatoire(client):
    client_id = enregistrer(client)
    params = parametres(client_id, "trop-court")
    r = client.get("/oauth/autoriser/", params=params, follow_redirects=False)
    assert r.status_code == 302 and "error=invalid_request" in r.headers["location"]


def test_mauvais_verificateur_pkce(client):
    client_id = enregistrer(client)
    _, defi = pkce()
    r = client.post("/oauth/autoriser/", data={**parametres(client_id, defi), "decision": "autoriser",
                                                "identifiant": UTILISATEUR, "mot_de_passe": MOT_DE_PASSE},
                    follow_redirects=False)
    code = parse_qs(urlsplit(r.headers["location"]).query)["code"][0]
    r = client.post("/oauth/jeton/", data={"grant_type": "authorization_code", "code": code, "client_id": client_id,
                                           "redirect_uri": RETOUR, "code_verifier": secrets.token_urlsafe(48)})
    assert r.status_code == 400 and r.json()["error"] == "invalid_grant"


# --------------------------------------------------------------------------- jetons

def test_renouvellement_des_jetons(client):
    client_id, jetons = obtenir_jetons(client)
    r = client.post("/oauth/jeton/", data={"grant_type": "refresh_token", "refresh_token": jetons["refresh_token"],
                                           "client_id": client_id})
    assert r.status_code == 200
    nouveaux = r.json()
    # L'ancien jeton d'accès ne marche plus, le nouveau oui.
    assert appel(client, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "ping"}).status_code == 401
    assert appel(client, nouveaux["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "ping"}).status_code == 200
    # L'ancien jeton de renouvellement est usé.
    r = client.post("/oauth/jeton/", data={"grant_type": "refresh_token", "refresh_token": jetons["refresh_token"]})
    assert r.status_code == 400


def test_les_jetons_survivent_a_un_redemarrage(tmp_path):
    base = str(tmp_path / "base.sqlite3")
    transport = httpx.ASGITransport(app=PONT)
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, base, "http://pont/mcp", transport=transport,
                            http_local=True, attente_echec=0)
    with TestClient(app) as c:
        _, jetons = obtenir_jetons(c)
    app2 = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, base, "http://pont/mcp", transport=transport,
                             http_local=True, attente_echec=0)
    with TestClient(app2) as c:
        assert appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "ping"}).status_code == 200


# --------------------------------------------------------------------------- passage vers le pont

def test_sans_jeton_401_avec_indication(client):
    r = client.post("/mcp", json={"jsonrpc": "2.0", "id": 1, "method": "initialize"})
    assert r.status_code == 401
    assert "resource_metadata=" in r.headers["www-authenticate"]
    assert recu_par_le_pont == []


def test_faux_jeton_refuse(client):
    r = appel(client, "nimporte-quoi", {"jsonrpc": "2.0", "id": 1, "method": "initialize"})
    assert r.status_code == 401 and 'error="invalid_token"' in r.headers["www-authenticate"]


def test_transmission_au_pont(client):
    _, jetons = obtenir_jetons(client)
    r = appel(client, jetons["access_token"], {"jsonrpc": "2.0", "id": 7, "method": "initialize"},
              **{"Mcp-Protocol-Version": "2025-06-18"})
    assert r.status_code == 200 and r.json()["result"]["recu"] == "initialize"
    assert r.headers["mcp-session-id"] == "session-1"
    assert r.headers["x-accel-buffering"] == "no"
    recu = recu_par_le_pont[-1]["entetes"]
    assert "authorization" not in recu            # le jeton ne sort pas du portier
    assert recu["mcp-protocol-version"] == "2025-06-18"


@pytest.mark.parametrize("format_", ["json", "sse"])
def test_outil_dangereux_retire_de_la_liste(client, format_):
    _, jetons = obtenir_jetons(client)
    r = appel(client, jetons["access_token"],
              {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {"format": format_}})
    assert r.status_code == 200
    texte = r.text
    assert "browser_navigate" in texte and "browser_click" in texte
    assert "browser_run_code_unsafe" not in texte


def test_outil_dangereux_bloque(client):
    _, jetons = obtenir_jetons(client)
    avant = len(recu_par_le_pont)
    r = appel(client, jetons["access_token"], {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                                               "params": {"name": "browser_run_code_unsafe", "arguments": {}}})
    assert r.json()["error"]["code"] == -32601
    assert len(recu_par_le_pont) == avant          # rien n'est parti vers le pont


def test_origine_etrangere_refusee(client):
    _, jetons = obtenir_jetons(client)
    r = appel(client, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "ping"},
              Origin="https://pirate.example")
    assert r.status_code == 403


def test_pont_injoignable(tmp_path):
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, str(tmp_path / "b.sqlite3"), "http://127.0.0.1:9/mcp",
                            http_local=True, attente_echec=0)
    with TestClient(app) as c:
        _, jetons = obtenir_jetons(c)
        r = appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "ping"})
        assert r.status_code == 502 and r.json()["error"] == "pont_injoignable"



# --------------------------------------------------------------------------- conversations inactives

@pytest.fixture
def portier_avec_horloge(tmp_path):
    """Portier dont on règle l'heure à la main (inactivité au bout de 3600 s)."""
    recu_par_le_pont.clear()
    instant = [0.0]
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, str(tmp_path / "base.sqlite3"), "http://pont/mcp",
                            transport=httpx.ASGITransport(app=PONT), http_local=True, attente_echec=0,
                            duree_inactivite=3600, intervalle_menage=10_000, horloge=lambda: instant[0])
    with TestClient(app, base_url="http://nas.test") as c:
        yield c, app, instant


def suppressions_recues():
    return [r["entetes"].get("mcp-session-id") for r in recu_par_le_pont if r["methode"] == "DELETE"]


def test_conversation_inactive_fermee(portier_avec_horloge):
    c, app, instant = portier_avec_horloge
    _, jetons = obtenir_jetons(c)
    appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "initialize"},
          **{"Mcp-Protocol-Version": "2025-06-18"})
    assert "session-1" in app.state.sessions
    instant[0] = 3700                       # plus d'une heure sans activité
    assert c.portal.call(app.state.menage) == 1
    assert suppressions_recues() == ["session-1"]   # le pont a reçu la fermeture
    assert "session-1" not in app.state.sessions


def test_conversation_active_gardee(portier_avec_horloge):
    c, app, instant = portier_avec_horloge
    _, jetons = obtenir_jetons(c)
    appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "initialize"})
    instant[0] = 3000
    appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 2, "method": "ping"}, **{"Mcp-Session-Id": "session-1"})
    instant[0] = 3700                       # 700 s depuis la dernière activité
    assert c.portal.call(app.state.menage) == 0
    assert suppressions_recues() == []


def test_conversation_fermee_par_claude_n_est_plus_suivie(portier_avec_horloge):
    c, app, instant = portier_avec_horloge
    _, jetons = obtenir_jetons(c)
    appel(c, jetons["access_token"], {"jsonrpc": "2.0", "id": 1, "method": "initialize"})
    c.delete("/mcp", headers={"Authorization": f"Bearer {jetons['access_token']}", "Mcp-Session-Id": "session-1"})
    assert "session-1" not in app.state.sessions
    instant[0] = 9999
    assert c.portal.call(app.state.menage) == 0


# --------------------------------------------------------------------------- secrets

def taper(client, jeton, texte, outil="browser_type"):
    arguments = ({"target": "e1", "text": texte} if outil == "browser_type"
                 else {"fields": [{"name": "Mot de passe", "type": "textbox", "target": "e1", "value": texte}]})
    return appel(client, jeton, {"jsonrpc": "2.0", "id": 9, "method": "tools/call",
                                 "params": {"name": outil, "arguments": arguments}},
                 **{"Mcp-Session-Id": "session-1"})


def outils_recus():
    return [json.loads(r["corps"]).get("params", {}).get("name") for r in recu_par_le_pont if r["corps"]]


@pytest.mark.parametrize("outil", ["browser_type", "browser_fill_form"])
def test_secret_tape_sur_son_site(client, outil):
    _, jetons = obtenir_jetons(client)
    r = taper(client, jetons["access_token"], "EDF_MOT_DE_PASSE", outil)
    assert r.status_code == 200 and "error" not in r.json()
    assert outils_recus()[-2:] == ["browser_tabs", outil]      # vérification, puis frappe
    verification = recu_par_le_pont[-2]["entetes"]
    assert verification["mcp-session-id"] == "session-1"        # même session que Claude
    assert "authorization" not in verification


def test_secret_refuse_sur_un_autre_site(client):
    _, jetons = obtenir_jetons(client)
    for url in ("https://edf.fr.pirate.example/connexion", "https://pirate-edf.fr/", "about:blank"):
        onglet["url"] = url
        avant = len(recu_par_le_pont)
        r = taper(client, jetons["access_token"], "EDF_MOT_DE_PASSE")
        assert r.json()["error"]["code"] == -32602, url
        assert "Rien n'a été tapé" in r.json()["error"]["message"]
        assert outils_recus()[avant:] == ["browser_tabs"]        # rien n'a été tapé


def test_secret_sans_site_toujours_refuse(client):
    _, jetons = obtenir_jetons(client)
    r = taper(client, jetons["access_token"], "SANS_SITE")
    assert "pas de site autorisé" in r.json()["error"]["message"]
    assert "browser_type" not in outils_recus()


def test_texte_ordinaire_sans_controle(client):
    _, jetons = obtenir_jetons(client)
    r = taper(client, jetons["access_token"], "facture novembre")
    assert r.status_code == 200 and "error" not in r.json()
    assert outils_recus()[-1:] == ["browser_type"] and "browser_tabs" not in outils_recus()


def test_lecture_des_fichiers_de_secrets(tmp_path):
    fichier = tmp_path / "s.env"
    fichier.write_text("# c\n\nA=1\nB = \"deux\"\nmauvaise ligne\n", encoding="utf-8")
    assert portier.lire_env(fichier) == {"A": "1", "B": "deux"}
    assert portier.lire_env(tmp_path / "absent.env") == {}
    assert portier.hote_autorise("espace-client.edf.fr", ["edf.fr"])
    assert not portier.hote_autorise("edf.fr.pirate.example", ["edf.fr"])


# --------------------------------------------------------------------------- appels d'outils

def outil(client, jeton, nom, arguments):
    return appel(client, jeton, {"jsonrpc": "2.0", "id": 11, "method": "tools/call",
                                 "params": {"name": nom, "arguments": arguments}},
                 **{"Mcp-Session-Id": "session-1"})


def resultat_sse(reponse):
    return [json.loads(ligne[5:]) for ligne in reponse.text.split("\n") if ligne.startswith("data:")][0]["result"]


def test_script_evaluate_limite_dans_le_temps(client):
    _, jetons = obtenir_jetons(client)
    script = "async () => { await new Promise(() => {}); } // ne finit jamais"
    r = outil(client, jetons["access_token"], "browser_evaluate", {"function": script, "element": "x"})
    assert r.status_code == 200
    envoye = json.loads(recu_par_le_pont[-1]["corps"])["params"]["arguments"]
    assert envoye["element"] == "x"                       # le reste n'est pas touché
    assert script + "\n" in envoye["function"]            # le script d'origine, entier
    assert "Promise.race" in envoye["function"] and "30000" in envoye["function"]
    assert "Délai dépassé" in envoye["function"]


def test_telechargement_n_est_pas_une_erreur(client, capsys):
    _, jetons = obtenir_jetons(client)
    r = outil(client, jetons["access_token"], "browser_navigate", {"url": "https://banque.example/releve.pdf"})
    resultat = resultat_sse(r)
    assert "isError" not in resultat
    assert resultat["content"][0]["text"].startswith("### Result\nTéléchargement lancé")
    assert "Outil browser_navigate : ok (" in capsys.readouterr().out


def test_conseil_quand_chrome_ne_repond_plus(client, capsys):
    _, jetons = obtenir_jetons(client)
    onglet["chrome_muet"] = True
    resultat = resultat_sse(outil(client, jetons["access_token"], "browser_snapshot", {}))
    assert resultat["isError"] is True
    assert "retrieving websocket url" in resultat["content"][0]["text"]   # l'erreur d'origine reste
    assert "veilleur" in resultat["content"][-1]["text"]
    journal = capsys.readouterr().out
    assert "Outil browser_snapshot : erreur : Error: browserType.connectOverCDP" in journal


def test_journal_des_appels(client, capsys):
    _, jetons = obtenir_jetons(client)
    outil(client, jetons["access_token"], "browser_click", {"target": "e3"})
    outil(client, jetons["access_token"], "browser_run_code_unsafe", {})
    journal = capsys.readouterr().out.splitlines()
    assert any(ligne.startswith("Outil browser_click : ok (0,") for ligne in journal)
    assert any(ligne.startswith("Outil browser_run_code_unsafe : refusé par le portier") for ligne in journal)


def test_appel_trop_long_rend_la_main(tmp_path, capsys):
    app = portier.creer_app(UTILISATEUR, MOT_DE_PASSE, str(tmp_path / "base.sqlite3"), "http://pont/mcp",
                            transport=httpx.ASGITransport(app=PONT), http_local=True, attente_echec=0,
                            delai_outil=0.3)
    with TestClient(app, base_url="http://nas.test") as c:
        _, jetons = obtenir_jetons(c)
        r = outil(c, jetons["access_token"], "browser_wait_for", {"time": 5})
        assert r.status_code == 200
        resultat = r.json()["result"]
        assert resultat["isError"] is True and "pas répondu en 0.3 s" in resultat["content"][0]["text"]
        assert "erreur : pas de réponse du pont en 0.3 s" in capsys.readouterr().out
        # L'appel suivant passe normalement.
        r = outil(c, jetons["access_token"], "browser_click", {"target": "e1"})
        assert r.json()["result"]["recu"] == "tools/call"
