#!/bin/bash
# =====================================================================
#  Démarrage du pont MCP.
#
#  1. On attend que Chrome RÉPONDE (pas seulement que son port soit
#     ouvert : un Chrome figé garde son port ouvert mais ne répond plus).
#     Deux façons de le joindre :
#     - nouveau plan (conteneurs indépendants) : par le relais du
#       conteneur chrome (chrome:9223). On démarre alors notre propre
#       relais (relais-cdp.js), qui rend la prise de Chrome disponible ici,
#       sur 127.0.0.1:9222 ;
#     - ancien plan (pont dans le réseau de Chrome) : la prise de Chrome
#       est directement là, sur 127.0.0.1:9222. Pas de relais : surtout ne
#       pas lui prendre son port.
#  2. Playwright MCP se branche sur 127.0.0.1:9222 et sert les outils de
#     Claude sur le port 8931, pour le portier.
#
#  Si Playwright MCP s'arrête, le conteneur s'arrête aussi, et Docker le
#  relance (restart: unless-stopped).
# =====================================================================

# Heure de France dans le journal (sauf si docker-compose.yml en donne une autre).
export TZ="${TZ:-Europe/Paris}"
dire() { echo "[pont] $(date '+%d/%m/%Y %H:%M:%S') $*"; }

CHROME="${CHROME_HOTE:-chrome}"
PORT_RELAIS="${CHROME_PORT_RELAIS:-9223}"

# Vrai si la prise de Chrome (via $1:$2) répond vraiment, en 5 s au plus.
# (Petite requête web écrite à la main : l'image du pont n'a pas curl.
# Chrome ne répond qu'aux requêtes « HTTP/1.1 », pas aux « HTTP/1.0 ».)
repond() {
  timeout 5 bash -c '
    exec 3<>"/dev/tcp/$1/$2" || exit 1
    printf "GET /json/version HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n" >&3
    head -c 12 <&3' _ "$1" "$2" 2> /dev/null | grep -q '^HTTP/1\.1 200'
}

# On attend Chrome 2 minutes au plus, en espaçant de plus en plus les essais.
mode=""
attendu=0
for pause in 2 2 2 4 4 8 8 15 15 30 30; do
  if repond 127.0.0.1 9222; then mode="direct"; break; fi
  if repond "$CHROME" "$PORT_RELAIS"; then mode="relais"; break; fi
  case "$attendu" in
    0) dire "En attente de Chrome (conteneur chrome-nas)…" ;;
    10|45|90) dire "Chrome ne répond pas encore (prise de pilotage muette) : j'attends. S'il est figé, son veilleur le relancera ; sinon, redémarre le conteneur chrome-nas." ;;
  esac
  sleep "$pause"
  attendu=$((attendu + pause))
done
if [ -z "$mode" ]; then
  dire "⚠️ Chrome ne répond toujours pas après 2 minutes. Je démarre quand même : le pont se branchera sur Chrome dès qu'il répondra."
  dire "   S'il ne revient pas : Container Manager → chrome-nas → Action → Redémarrer."
  # Nouveau plan supposé (le relais suivra Chrome quand il reviendra).
  mode="relais"
else
  dire "Chrome répond (après ${attendu} s d'attente)."
fi

RELAIS=""
if [ "$mode" = "relais" ]; then
  node relais-cdp.js &
  RELAIS=$!
else
  dire "Chrome est dans le même réseau que le pont (ancien plan) : connexion directe, sans relais."
fi

# Secrets : mots de passe que le pont tape à la place de Claude, sans qu'il
# les voie (Claude écrit le NOM du secret, le pont tape la valeur, et la
# valeur est masquée dans tout ce qui revient à Claude). Fichier
# donnees/secrets/secrets.env du NAS ; le portier vérifie le site (sites.env).
SECRETS="${PONT_SECRETS:-/secrets/secrets.env}"
if [ -f "$SECRETS" ] && grep -qE '^[A-Za-z_][A-Za-z0-9_]*=' "$SECRETS"; then
  set -- "$@" --secrets "$SECRETS"
  echo "Secrets chargés : $(grep -cE '^[A-Za-z_][A-Za-z0-9_]*=' "$SECRETS")."
fi

node node_modules/@playwright/mcp/cli.js "$@" &
PONT=$!

# Arrêt propre quand Docker arrête le conteneur.
trap 'kill "$PONT" $RELAIS 2>/dev/null; wait; exit 0' TERM INT

wait "$PONT"
code=$?
[ -n "$RELAIS" ] && kill "$RELAIS" 2>/dev/null
echo "⚠️ Le pont MCP s'est arrêté (code $code) : Docker va le relancer."
exit "${code:-1}"
