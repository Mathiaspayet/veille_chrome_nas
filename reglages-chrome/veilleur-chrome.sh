#!/usr/bin/with-contenv bash
# =====================================================================
#  Veilleur de Chrome. Toutes les 20 secondes, il vérifie que Chrome :
#   1. est OUVERT : sinon (croix de la fenêtre, plantage…), il le relance ;
#   2. RÉPOND sur sa « prise » de pilotage (port 9222, celle du pont MCP) :
#      un Chrome ouvert mais figé ne répond plus. Après 3 essais ratés de
#      suite (30 à 50 secondes), le veilleur l'arrête de force puis le
#      relance. Les actions du pont en attente se terminent alors par une
#      erreur, au lieu de rester bloquées.
#  Il surveille aussi le relais (port 9223) qui rend cette prise
#  accessible au pont, et le redémarre s'il ne répond plus.
#
#  Ce fichier est lancé en permanence par le conteneur chrome-nas (c'est
#  un « service personnalisé » de l'image linuxserver, déposé dans
#  /custom-services.d). Ses messages apparaissent dans le journal du
#  conteneur : Container Manager → chrome-nas → Journal.
#
#  Ne pas modifier sur le NAS : il est remplacé par la tâche « Mettre à
#  jour le projet », et doit appartenir à root (chrome-nas.sh s'en charge).
# =====================================================================

dire() { echo "[veilleur-chrome] $(date '+%d/%m/%Y %H:%M:%S') $*"; }

# Réglages de la session du Chrome en marche, mémorisés pour pouvoir le
# relancer à l'identique (même écran, même bureau).
MEMOIRE=/tmp/veilleur-chrome.reglages

# Adresses qui doivent répondre : la prise de Chrome et le relais.
PRISE=http://127.0.0.1:9222/json/version
RELAIS=http://127.0.0.1:9223/json/version

# Journal de Chrome du lancement en cours (voir options-chrome.sh).
JOURNAL_CHROME=/config/journaux-chrome/chrome-actuel.log

# Au plus 3 arrêts forcés par heure : au-delà, le problème ne vient pas
# d'un blocage passager, et relancer Chrome sans fin le rendrait
# inutilisable.
ARRETS_MAX_PAR_HEURE=3

# Numéro du processus principal de Chrome (vide s'il est fermé).
chrome_principal() { pgrep -o -f '^/usr/lib/chromium/chromium' || true; }

# Vrai si l'adresse répond en moins de 5 secondes.
repond() { curl -fs -o /dev/null -m 5 "$1"; }

# Remplit le tableau « reglages » pour relancer Chrome DANS le bureau.
preparer_reglages() {
  reglages=()
  local variable
  if [ -s "$MEMOIRE" ]; then
    # Cas habituel : les réglages exacts du Chrome lancé par le bureau.
    while IFS= read -r -d '' variable; do reglages+=("$variable"); done < "$MEMOIRE"
    return 0
  fi
  # Secours (Chrome fermé avant d'avoir été mémorisé) : on part des
  # réglages du gestionnaire de fenêtres (labwc)… mais labwc s'affiche
  # lui-même sur l'écran de l'affichage à distance, qui montre tout en
  # plein écran : il faut prendre l'écran que labwc offre à SES fenêtres.
  local session ecran_parent x_parent runtime ecran x
  session="$(pgrep -o -x labwc || true)"
  [ -n "$session" ] || return 1
  while IFS= read -r -d '' variable; do
    case "$variable" in
      WAYLAND_DISPLAY=*) ecran_parent="${variable#*=}" ;;
      DISPLAY=*) x_parent="${variable#*=}" ;;
      *) reglages+=("$variable") ;;
    esac
    case "$variable" in XDG_RUNTIME_DIR=*) runtime="${variable#*=}" ;; esac
  done < <(s6-setuidgid abc cat "/proc/$session/environ" 2>/dev/null)
  ecran="$(ls -1 "${runtime:-/config/.XDG}" 2>/dev/null | grep -E '^wayland-[0-9]+$' | grep -vx "${ecran_parent:-}" | head -n 1)"
  x="$(ls -1 /tmp/.X11-unix 2>/dev/null | sed -n 's/^X\([0-9]*\)$/:\1/p' | grep -vx "${x_parent:-}" | head -n 1)"
  [ -n "$ecran" ] || return 1
  reglages+=("WAYLAND_DISPLAY=$ecran" "LABWC_PID=$session" "XDG_CURRENT_DESKTOP=labwc:wlroots")
  [ -n "$x" ] && reglages+=("DISPLAY=$x")
  return 0
}

# Recopie la fin du journal de Chrome dans celui du conteneur : c'est ce
# qui permettra de comprendre pourquoi il s'est figé.
montrer_fin_du_journal() {
  if [ -s "$JOURNAL_CHROME" ]; then
    dire "Dernières lignes du journal de Chrome (donnees/chrome/journaux-chrome) :"
    tail -n 25 "$JOURNAL_CHROME" | cut -c1-300 | sed 's/^/[chrome] /'
  fi
}

# Arrête Chrome de force (kill -9 : marche même s'il est figé), avec tous
# ses processus (onglets, affichage…). Au redémarrage, Chrome rouvre les
# onglets de la session précédente (politique RestoreOnStartup).
arreter_de_force() {
  local essai
  for essai in 1 2 3; do
    pkill -9 -f '^/usr/lib/chromium/chromium' 2> /dev/null
    sleep 2
    [ -z "$(chrome_principal)" ] && return 0
  done
  return 1
}

# Le journal de Chrome ne doit pas remplir le disque : au-delà de 20 Mo,
# on ne garde que les 5 derniers Mo (Chrome continue d'écrire à la suite).
limiter_le_journal() {
  local taille
  taille="$(stat -L -c %s "$JOURNAL_CHROME" 2> /dev/null || echo 0)"
  if [ "$taille" -gt 20971520 ]; then
    tail -c 5242880 "$JOURNAL_CHROME" > /tmp/veilleur-chrome.journal \
      && cat /tmp/veilleur-chrome.journal > "$JOURNAL_CHROME"
    rm -f /tmp/veilleur-chrome.journal
  fi
}

# Laisse le temps au bureau et à Chrome de démarrer avec le conteneur.
sleep 90
dire "en service : je vérifie toutes les 20 secondes que Chrome est ouvert et qu'il répond."

echecs=0           # essais ratés de suite sur la prise de Chrome
echecs_relais=0    # essais ratés de suite sur le relais
arrets=()          # heures (en secondes) des derniers arrêts forcés

while true; do
  principal="$(chrome_principal)"
  if [ -n "$principal" ]; then
    # Chrome tourne : on mémorise (ou rafraîchit) ses réglages.
    if s6-setuidgid abc cat "/proc/$principal/environ" > "$MEMOIRE.tmp" 2>/dev/null && [ -s "$MEMOIRE.tmp" ]; then
      chmod 600 "$MEMOIRE.tmp" && mv -f "$MEMOIRE.tmp" "$MEMOIRE"
    fi
    limiter_le_journal

    if repond "$PRISE"; then
      [ "$echecs" -gt 0 ] && dire "Chrome répond de nouveau."
      echecs=0
      # Chrome va bien : le relais vers le pont répond-il aussi ?
      if repond "$RELAIS"; then
        echecs_relais=0
      else
        echecs_relais=$((echecs_relais + 1))
        if [ "$echecs_relais" -ge 3 ]; then
          dire "⚠️ Le relais de la prise de pilotage (port 9223) ne répond plus : je le redémarre."
          # Arrêt forcé (un relais figé n'obéit pas à un arrêt poli) : le
          # gestionnaire de services de l'image (s6) le relance aussitôt.
          s6-svc -k /run/service/custom-svc-relais-cdp
          echecs_relais=0
        fi
      fi
    else
      echecs=$((echecs + 1))
      if [ "$echecs" -lt 3 ]; then
        dire "Chrome est ouvert mais ne répond pas (essai $echecs sur 3) : je revérifie dans 10 secondes."
        sleep 10
        continue
      fi
      echecs=0
      # On ne garde que les arrêts forcés de la dernière heure.
      maintenant="$(date +%s)"
      recents=()
      for moment in "${arrets[@]}"; do
        [ $((maintenant - moment)) -lt 3600 ] && recents+=("$moment")
      done
      arrets=("${recents[@]}")
      if [ "${#arrets[@]}" -ge "$ARRETS_MAX_PAR_HEURE" ]; then
        dire "⚠️ Chrome ne répond toujours pas, après $ARRETS_MAX_PAR_HEURE arrêts forcés en une heure : je n'insiste pas."
        dire "   Redémarre le conteneur chrome-nas (Container Manager → chrome-nas → Action → Redémarrer)."
        sleep 600
        continue
      fi
      dire "⚠️ Chrome est ouvert mais ne répond plus depuis plus de 30 secondes (il est figé) : je l'arrête de force pour le relancer."
      montrer_fin_du_journal
      arrets+=("$maintenant")
      if arreter_de_force; then
        dire "Chrome est arrêté. Relance dans un instant (les onglets seront rouverts)."
      else
        dire "❌ Impossible d'arrêter Chrome. Redémarre le conteneur chrome-nas (Container Manager)."
      fi
      continue
    fi
  elif ! preparer_reglages; then
    dire "Chrome est fermé, mais le bureau n'est pas encore prêt : j'attends."
  else
    dire "Chrome était fermé : je le relance."
    # Même lancement que le menu du bureau (« Chromium »), avec
    # l'utilisateur du bureau ; les options (port 9222, français, journal)
    # viennent de /etc/chromium.d.
    s6-setuidgid abc env -i "${reglages[@]}" setsid /usr/bin/wrapped-chromium > /dev/null 2>&1 &
    # Laisse à Chrome le temps de démarrer avant de revérifier.
    sleep 40
    if [ -n "$(chrome_principal)" ]; then
      dire "Chrome est relancé."
    else
      dire "Chrome n'a pas redémarré : nouvel essai dans une minute."
      sleep 20
    fi
  fi
  sleep 20
done
