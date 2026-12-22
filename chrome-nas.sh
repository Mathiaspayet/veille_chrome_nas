#!/bin/bash
# =====================================================================
#  Télécommande du projet, appelée par le Planificateur de tâches
#  du Synology (utilisateur root). Elle remplace les commandes
#  qu'on taperait sinon en SSH.
#
#  À écrire dans la case « Script défini par l'utilisateur » :
#    bash /volume1/docker/veille_chrome_nas/chrome-nas.sh demarrer
#    bash /volume1/docker/veille_chrome_nas/chrome-nas.sh arreter
#    bash /volume1/docker/veille_chrome_nas/chrome-nas.sh mettre-a-jour
#
#  Les actions :
#    demarrer : télécharge Chrome, le pont MCP et le portier (les deux
#               derniers sont fabriqués par GitHub), puis démarre le
#               tout. Sans danger : on peut la relancer. Ensuite, les
#               mises à jour sont faites par le Watchtower déjà présent
#               sur le NAS (portée gestion-locative).
#    arreter  : arrête et retire les 3 conteneurs (pour libérer la mémoire
#               du NAS). Tes données restent dans donnees/.
#    mettre-a-jour : regarde sur GitHub s'il existe une nouvelle version
#               du projet. Si non : ne fait rien (et n'écrit rien). Si
#               oui : télécharge les fichiers (sans toucher à reglages.env
#               ni à donnees/), puis enchaîne avec « demarrer ». La tâche
#               qui l'appelle tourne toutes les heures : tout ce qui est
#               fusionné sur GitHub arrive donc seul sur le NAS.
#
#  La tâche « Mettre à jour le projet » utilise une ligne plus longue, qui
#  télécharge d'abord la dernière version de ce script lui-même dans le
#  dossier du projet (voir README) : elle marche même sur une installation
#  vide ou ancienne.
#
#  Les 3 conteneurs forment un « projet » (veille_chrome_nas), visible
#  dans Container Manager > Projet une fois qu'il y a été créé (voir
#  README, étape 8). Container Manager et ce script agissent sur le même
#  projet : même docker-compose.yml, mêmes réglages (fichier .env,
#  fabriqué ici à partir de reglages.env).
#
#  Tout ce qui se passe est noté dans donnees/journal.txt
# =====================================================================

set -u

# --- Préparatifs ------------------------------------------------------

# Le dossier du projet = celui où se trouve ce script (ou celui donné
# par DOSSIER_PROJET, quand le script est lancé depuis un autre endroit).
DOSSIER="${DOSSIER_PROJET:-$(cd "$(dirname "$0")" && pwd)}"
if [ ! -d "$DOSSIER" ]; then
  echo "❌ Le dossier du projet $DOSSIER n'existe pas : crée-le d'abord dans File Station." >&2
  exit 1
fi
cd "$DOSSIER" || exit 1

# Sur Synology, Docker est rangé dans /usr/local/bin.
export PATH="/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin:$PATH"

# Les fichiers créés appartiendront au même utilisateur que le dossier
# du projet (toi), pour que tu puisses les ouvrir et les supprimer.
PUID="$(ls -nd "$DOSSIER" | awk '{print $3}')"
PGID="$(ls -nd "$DOSSIER" | awk '{print $4}')"

# Le Docker de Synology refuse de démarrer un conteneur si un dossier
# qu'on lui « prête » n'existe pas encore (« Bind mount failed ») :
# on les crée donc à l'avance, et on te les attribue.
#  - chrome/Downloads : les téléchargements de Chrome, lus par l'appli
#    gestion-locative (factures, relevés) ;
#  - a-deposer : fichiers préparés par gestion-locative, que Claude dépose
#    sur un site (portail du comptable) avec le pont.
#  - secrets : mots de passe que le pont tape sans que Claude les voie
#    (secrets.env) et site autorisé pour chacun (sites.env).
mkdir -p "$DOSSIER/donnees/chrome/Downloads" "$DOSSIER/donnees/portier" "$DOSSIER/donnees/a-deposer" \
  "$DOSSIER/donnees/secrets"
chown "$PUID:$PGID" "$DOSSIER/donnees" "$DOSSIER/donnees/chrome" "$DOSSIER/donnees/chrome/Downloads" \
  "$DOSSIER/donnees/portier" "$DOSSIER/donnees/a-deposer" "$DOSSIER/donnees/secrets" 2>/dev/null
# Modèles des deux fichiers de secrets, créés une seule fois (jamais écrasés).
if [ ! -e "$DOSSIER/donnees/secrets/secrets.env" ]; then
  cat > "$DOSSIER/donnees/secrets/secrets.env" <<'MODELE'
# Mots de passe que le pont tape à la place de Claude, sans qu'il les voie.
# Une ligne par secret : NOM=valeur (sans espace autour du =).
# Claude écrit le NOM (ex. EDF_MOT_DE_PASSE) ; le pont tape la valeur.
# Chaque NOM doit aussi avoir son site dans sites.env, sinon il est refusé.
# Après une modification : redémarrer le conteneur « pont-mcp »
# (Container Manager > Conteneur > pont-mcp > Action > Redémarrer).
# Ne JAMAIS mettre ici le code de la banque.
#EDF_IDENTIFIANT=ton.adresse@exemple.fr
#EDF_MOT_DE_PASSE=ton-mot-de-passe-edf
MODELE
fi
if [ ! -e "$DOSSIER/donnees/secrets/sites.env" ]; then
  cat > "$DOSSIER/donnees/secrets/sites.env" <<'MODELE'
# Site où chaque secret peut être tapé : NOM=domaine (plusieurs domaines :
# séparés par des virgules). Le portier refuse ailleurs.
EDF_IDENTIFIANT=edf.fr
EDF_MOT_DE_PASSE=edf.fr
MODELE
fi
chown "$PUID:$PGID" "$DOSSIER/donnees/secrets/secrets.env" "$DOSSIER/donnees/secrets/sites.env" 2>/dev/null
# Lisibles par le pont (utilisateur « node » du conteneur), en lecture seule.
chmod 644 "$DOSSIER/donnees/secrets/secrets.env" "$DOSSIER/donnees/secrets/sites.env" 2>/dev/null
JOURNAL="$DOSSIER/donnees/journal.txt"
# Numéro de la version du projet installée (écrit après une mise à jour réussie).
VERSION_INSTALLEE="$DOSSIER/donnees/version.txt"

# Le veilleur et le relais de Chrome sont des « services personnalisés »
# de l'image linuxserver : par sécurité, elle exige qu'ils appartiennent à
# root et que personne d'autre ne puisse les modifier.
for service in veilleur-chrome.sh relais-cdp.sh; do
  if [ -f "$DOSSIER/reglages-chrome/$service" ]; then
    chown 0:0 "$DOSSIER/reglages-chrome/$service" 2>/dev/null
    chmod 644 "$DOSSIER/reglages-chrome/$service" 2>/dev/null
  fi
done

# Empreinte des réglages de Chrome (un résumé de leur contenu). Docker ne
# voit pas qu'un fichier monté a changé ; cette empreinte, mise en
# étiquette du conteneur chrome (docker-compose.yml), change avec eux : à
# la mise à jour suivante, Docker recrée alors le conteneur et Chrome
# redémarre avec les nouveaux réglages (veilleur, options, politiques).
EMPREINTE_REGLAGES_CHROME="$(cat "$DOSSIER"/reglages-chrome/* 2>/dev/null | sha256sum | cut -c1-16)"

# Le journal ne garde que les 2000 dernières lignes.
if [ -f "$JOURNAL" ] && [ "$(wc -l < "$JOURNAL")" -gt 2000 ]; then
  tail -n 2000 "$JOURNAL" > "$JOURNAL.tmp" && mv "$JOURNAL.tmp" "$JOURNAL"
fi

# Écrit une ligne datée dans le journal (et à l'écran).
journal() { echo "[$(date '+%d/%m/%Y %H:%M:%S')] $*" | tee -a "$JOURNAL"; }

# Lance une commande et recopie tout ce qu'elle affiche dans le journal.
executer() { "$@" 2>&1 | tee -a "$JOURNAL"; return "${PIPESTATUS[0]}"; }

# Rend au propriétaire du dossier les fichiers créés par ce script.
rendre_les_fichiers() {
  chown "$PUID:$PGID" "$DOSSIER/donnees" "$JOURNAL" 2>/dev/null
  rm -f "$DOSSIER/.env.nouveau"
}
trap rendre_les_fichiers EXIT

# Trouve la commande « docker compose » (ou l'ancienne « docker-compose »).
if docker compose version > /dev/null 2>&1; then
  DC=(docker compose)
elif command -v docker-compose > /dev/null 2>&1; then
  DC=(docker-compose)
else
  journal "❌ Docker est introuvable. Installe le paquet « Container Manager » (étape 1 du guide)."
  exit 1
fi

# --- Vérification de reglages.env -------------------------------------

# Contenu de reglages.env sans ce que Windows peut y ajouter : retours à la
# ligne spéciaux (\r) et marqueur invisible au tout début (« BOM »).
reglages_propres() { tr -d '\r' < reglages.env | LC_ALL=C sed $'1s/^\xef\xbb\xbf//'; }

# Valeur d'un réglage de reglages.env, vide s'il est absent.
lire_reglage() { reglages_propres | sed -n "s/^$1=//p" | tail -n 1; }

# Première ligne du fichier .env, pour reconnaître celui fabriqué ici.
MARQUE_ENV="# Fabriqué par chrome-nas.sh : ne pas modifier (tes réglages sont dans reglages.env)."

# Fabrique le fichier .env, le seul que Docker ET Container Manager lisent
# d'eux-mêmes : les réglages de reglages.env (commentaires enlevés), plus
# les valeurs trouvées par ce script. Lisible par toi seul (mot de passe).
fabriquer_env() {
  # Un .env qui ne vient pas de ce script est mis de côté, pas écrasé.
  if [ -f .env ] && [ "$(head -n 1 .env)" != "$MARQUE_ENV" ]; then
    mv .env "donnees/ancien-env-$(date +%Y%m%d-%H%M%S).txt" \
      && journal "⚠️ Un autre fichier .env existait : il est mis de côté dans donnees/."
  fi
  if ! {
    rm -f .env.nouveau
    (umask 077
      {
        echo "$MARQUE_ENV"
        reglages_propres | sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d'
        echo
        echo "PUID=$PUID"
        echo "PGID=$PGID"
        echo "EMPREINTE_REGLAGES_CHROME=$EMPREINTE_REGLAGES_CHROME"
      } > .env.nouveau) && chown "$PUID:$PGID" .env.nouveau && mv -f .env.nouveau .env
  }; then
    journal "❌ Impossible d'écrire le fichier .env dans $DOSSIER (disque plein ?)."
    exit 1
  fi
}

verifier_reglages() {
  if [ ! -f reglages.env ]; then
    journal "❌ Le fichier reglages.env est introuvable dans $DOSSIER."
    journal "   Renomme reglages-exemple.env en reglages.env et remplis-le (étape 4 du guide)."
    exit 1
  fi
  local util mdp
  util="$(lire_reglage CHROME_UTILISATEUR)"
  mdp="$(lire_reglage CHROME_MOT_DE_PASSE)"
  if [ -z "$util" ]; then
    journal "❌ CHROME_UTILISATEUR est vide dans reglages.env."
    exit 1
  fi
  if [[ "$mdp" == *remplace-moi* ]] || [ "${#mdp}" -lt 12 ]; then
    journal "❌ Choisis un vrai mot de passe (au moins 12 caractères) pour CHROME_MOT_DE_PASSE dans reglages.env."
    exit 1
  fi
  if [[ ! "$mdp" =~ ^[A-Za-z0-9_-]+$ ]]; then
    journal "❌ Le mot de passe de reglages.env ne doit contenir que des lettres sans accents, des chiffres, - ou _."
    exit 1
  fi
  fabriquer_env
}

# Les images utilisées : celle de Chrome (linuxserver), et les deux
# fabriquées par GitHub pour ce projet.
declare -A IMAGES=(
  [chrome]="lscr.io/linuxserver/chromium:latest"
  [pont-mcp]="ghcr.io/mathiaspayet/veille_chrome_nas-pont-mcp:latest"
  [portier]="ghcr.io/mathiaspayet/veille_chrome_nas-portier:latest"
)

# Raccourci : docker compose sur notre projet (il lit .env tout seul).
compose() { executer "${DC[@]}" -f docker-compose.yml "$@"; }

# Numéro interne (identifiant) d'une image Docker, vide si absente.
id_image() { docker image inspect -f '{{.Id}}' "$1" 2>/dev/null; }

# --- Les actions -------------------------------------------------------

demarrer() {
  verifier_reglages
  local -A anciennes
  local nom
  for nom in "${!IMAGES[@]}"; do anciennes[$nom]="$(id_image "${IMAGES[$nom]}")"; done

  journal "Téléchargement des dernières versions de Chrome, du pont MCP et du portier"
  journal "(la 1re fois : environ 2 Go, patience)…"
  if ! compose pull --quiet; then
    for nom in "${!IMAGES[@]}"; do
      if [ -z "$(id_image "${IMAGES[$nom]}")" ]; then
        journal "❌ Impossible de télécharger « $nom » (${IMAGES[$nom]})."
        journal "   Pas d'Internet ? Ou, si c'est la première fois : les images du projet sont-elles"
        journal "   bien « publiques » sur GitHub ? (voir le guide, section pont MCP)"
        exit 1
      fi
    done
    journal "⚠️ Téléchargement impossible pour l'instant. On garde les versions déjà présentes."
  fi

  journal "Démarrage de Chrome, du pont MCP et du portier…"
  if ! compose up -d --remove-orphans; then
    journal "❌ Le démarrage a échoué. Les messages ci-dessus donnent la raison."
    exit 1
  fi

  # Ménage : le robot a été retiré du projet (on passe par le pont MCP).
  # Son image et son ancien dossier de code ne servent plus.
  local reste menage=""
  for reste in ghcr.io/mathiaspayet/veille_chrome_nas-robot:latest veille_chrome_nas-robot; do
    docker image rm "$reste" > /dev/null 2>&1 && menage=1
  done
  [ -n "$menage" ] && journal "Ménage : ancienne image du robot supprimée."
  if [ -d "$DOSSIER/robot" ]; then
    rm -rf "$DOSSIER/robot" && journal "Ménage : ancien dossier « robot » supprimé (tes captures restent dans donnees/captures)."
  fi

  # Supprime les anciennes versions remplacées, pour ne pas remplir le disque.
  for nom in "${!IMAGES[@]}"; do
    if [ -n "${anciennes[$nom]}" ] && [ "${anciennes[$nom]}" != "$(id_image "${IMAGES[$nom]}")" ]; then
      docker image rm "${anciennes[$nom]}" > /dev/null 2>&1 && journal "Ancienne version de « $nom » supprimée."
    fi
  done

  local port
  port="$(lire_reglage PORT_CHROME)"
  journal "✅ Chrome tourne. Ouvre https://IP-DU-NAS:${port:-3001} depuis ton PC."
  journal "✅ Pont MCP et portier démarrés (voir le guide pour les relier à Claude)."

  # Après une mise à jour réussie, on note la version installée : la
  # vérification de l'heure suivante saura qu'il n'y a plus rien à faire.
  if [ -n "${VERSION_A_NOTER:-}" ]; then
    echo "$VERSION_A_NOTER" > "$VERSION_INSTALLEE"
    chown "$PUID:$PGID" "$VERSION_INSTALLEE" 2>/dev/null
    journal "Version du projet installée : ${VERSION_A_NOTER:0:7}."
  fi
}

arreter() {
  verifier_reglages
  journal "Arrêt de Chrome et du pont MCP…"
  if ! compose down; then
    journal "❌ L'arrêt a échoué. Les messages ci-dessus donnent la raison."
    exit 1
  fi
  # Au cas où le projet aurait été créé sous un autre nom dans Container
  # Manager : ses conteneurs portent les mêmes noms et bloqueraient la suite.
  local nom
  for nom in chrome-nas pont-mcp portier-mcp; do
    if docker container inspect "$nom" > /dev/null 2>&1; then
      docker stop "$nom" > /dev/null 2>&1
      if ! executer docker rm "$nom"; then
        journal "❌ Le conteneur $nom n'a pas pu être retiré."
        exit 1
      fi
    fi
  done
  journal "✅ Chrome et le pont sont arrêtés, les conteneurs sont retirés. Tes connexions restent enregistrées pour la prochaine fois."
}

mettre_a_jour() {
  local depot="Mathiaspayet/veille_chrome_nas"
  # BRANCHE_PROJET permet de tester une autre branche (sinon : main).
  local branche="${BRANCHE_PROJET:-main}"
  local adresse sha tmp source
  # On demande d'abord à GitHub le numéro exact de la dernière version :
  # l'archive « par nom de branche » peut avoir quelques minutes de retard
  # (cache de GitHub), celle d'un numéro précis jamais.
  sha="$(curl -fsSL --max-time 30 -H 'Accept: application/vnd.github.sha' \
    "https://api.github.com/repos/$depot/commits/$branche" 2>/dev/null)"
  if [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    adresse="https://github.com/$depot/archive/$sha.tar.gz"
  else
    sha=""
    adresse="https://github.com/$depot/archive/refs/heads/$branche.tar.gz"
  fi

  # Déjà la dernière version ? Alors rien à faire, et rien à écrire dans
  # le journal (cette vérification a lieu toutes les heures).
  local installee=""
  [ -f "$VERSION_INSTALLEE" ] && installee="$(cat "$VERSION_INSTALLEE" 2>/dev/null)"
  if [ -n "$sha" ] && [ "$sha" = "$installee" ]; then
    exit 0
  fi
  # GitHub ne répond pas, mais une version tourne déjà : on réessaiera
  # à la prochaine vérification.
  if [ -z "$sha" ] && [ -n "$installee" ]; then
    exit 0
  fi

  journal "===== Tâche : mettre-a-jour ====="
  tmp="$(mktemp -d)"
  journal "Téléchargement de la dernière version du projet depuis GitHub (version ${sha:0:7})…"
  if ! curl -fsSL --max-time 300 -o "$tmp/projet.tar.gz" "$adresse"; then
    journal "❌ Téléchargement impossible (pas d'Internet, ou GitHub indisponible). Rien n'a été modifié."
    rm -rf "$tmp"; exit 1
  fi
  mkdir "$tmp/extrait"
  if ! tar -xzf "$tmp/projet.tar.gz" -C "$tmp/extrait"; then
    journal "❌ Archive illisible. Rien n'a été modifié."
    rm -rf "$tmp"; exit 1
  fi
  source="$(find "$tmp/extrait" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
  if [ ! -f "$source/docker-compose.yml" ] || [ ! -f "$source/chrome-nas.sh" ]; then
    journal "❌ Archive incomplète. Rien n'a été modifié."
    rm -rf "$tmp"; exit 1
  fi

  # Copie fichier par fichier. Jamais reglages.env ni donnees/ : tes
  # réglages et tes données restent intacts. Chaque fichier est d'abord
  # copié à côté, puis renommé : ce script peut ainsi se remplacer
  # lui-même pendant qu'il tourne.
  local fichier nb=0
  while IFS= read -r -d '' fichier; do
    fichier="${fichier#./}"
    mkdir -p "$DOSSIER/$(dirname "$fichier")"
    cp "$source/$fichier" "$DOSSIER/$fichier.nouveau" && mv -f "$DOSSIER/$fichier.nouveau" "$DOSSIER/$fichier"
    chown "$PUID:$PGID" "$DOSSIER/$fichier" 2>/dev/null
    nb=$((nb + 1))
  done < <(cd "$source" && find . -type f ! -path './donnees/*' ! -name 'reglages.env' -print0)
  # Les sous-dossiers créés pour l'occasion t'appartiennent aussi.
  while IFS= read -r -d '' fichier; do
    chown "$PUID:$PGID" "$DOSSIER/${fichier#./}" 2>/dev/null
  done < <(cd "$source" && find . -mindepth 1 -type d ! -path './donnees' ! -path './donnees/*' -print0)
  rm -rf "$tmp"
  journal "✅ Projet mis à jour ($nb fichiers, version ${sha:0:7}). Démarrage de la nouvelle version…"

  # On relance la NOUVELLE version du script pour la suite.
  rendre_les_fichiers
  trap - EXIT
  VERSION_A_NOTER="$sha" exec bash "$DOSSIER/chrome-nas.sh" demarrer
}

# --- Aiguillage ---------------------------------------------------------

ACTION="${1:-}"
[ $# -gt 0 ] && shift
# (mettre-a-jour écrit son propre en-tête, seulement s'il y a du nouveau)
[ "$ACTION" != "mettre-a-jour" ] && journal "===== Tâche : ${ACTION:-(aucune)} $* ====="
case "$ACTION" in
  demarrer) demarrer ;;
  arreter)  arreter ;;
  mettre-a-jour) mettre_a_jour ;;
  *)
    journal "❌ Action inconnue « $ACTION ». Choix possibles : demarrer, arreter, mettre-a-jour."
    exit 1
    ;;
esac
