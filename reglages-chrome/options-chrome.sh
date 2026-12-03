# Options de démarrage ajoutées à Chrome à CHAQUE lancement,
# y compris quand tu le relances depuis le menu du bureau.
# (Ce fichier est lu par Chromium au démarrage : ne pas le renommer.
# Il est lu par « sh » : pas de syntaxe propre à bash.)
#
#  --remote-debugging-port=9222 : la « prise » sur laquelle le pont MCP
#    se branche pour piloter Chrome. Elle n'est joignable que depuis
#    l'intérieur du conteneur (le relais la transmet au pont par le
#    réseau Docker du projet), jamais depuis ton réseau.
#  --lang=fr-FR : menus et sites en français.
#  --enable-logging --log-file=… : Chrome écrit son journal (messages
#    internes, erreurs) dans donnees/chrome/journaux-chrome, un fichier
#    par lancement (les 5 derniers sont gardés). Le lanceur de l'image
#    jette tout ce que Chrome affiche : sans ce fichier, impossible de
#    savoir pourquoi il s'est figé. chrome-actuel.log désigne toujours le
#    fichier du lancement en cours.
#
#  Avant le lancement, on note aussi dans le profil que Chrome s'était
#  arrêté normalement (voir plus bas).

export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --remote-debugging-port=9222 --lang=fr-FR"

# Si Chrome est déjà ouvert, ce lancement ne fait que lui passer la main
# (nouvelle fenêtre) : on ne touche ni à son profil ni à son journal.
if ! pgrep -f '^/usr/lib/chromium/chromium' > /dev/null 2>&1; then
  # Après un arrêt brutal (Chrome figé arrêté de force par son veilleur,
  # conteneur arrêté ou recréé, NAS éteint), Chrome se croit « planté » :
  # il n'affiche que « Restaurer les pages ? » au lieu de rouvrir ses
  # onglets, et n'enregistre plus les nouveaux tant que personne n'a
  # répondu (constaté). On note donc dans son profil que l'arrêt était
  # normal : il rouvre ses onglets comme après une fermeture ordinaire.
  for VEILLE_PREFERENCES in /config/.config/chromium/*/Preferences; do
    if [ -f "$VEILLE_PREFERENCES" ]; then
      sed -i 's/"exit_type":"Crashed"/"exit_type":"Normal"/g' "$VEILLE_PREFERENCES" 2> /dev/null
    fi
  done

  VEILLE_JOURNAUX=/config/journaux-chrome
  if mkdir -p "$VEILLE_JOURNAUX" 2> /dev/null; then
    # On ne garde que les 4 précédents, plus celui qui commence.
    ls -1t "$VEILLE_JOURNAUX"/chrome-2*.log 2> /dev/null | tail -n +5 | while read -r VEILLE_ANCIEN; do
      rm -f "$VEILLE_ANCIEN"
    done
    VEILLE_FICHIER="chrome-$(date +%Y-%m-%d_%Hh%Mm%S).log"
    ln -sfn "$VEILLE_FICHIER" "$VEILLE_JOURNAUX/chrome-actuel.log"
    export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --enable-logging --log-file=$VEILLE_JOURNAUX/$VEILLE_FICHIER --log-level=0"
  fi
fi
