// Surveillance des boîtes de dialogue des pages (alerte, confirmation,
// question) : le pont exécute ce module pour chaque onglet qu'il prend en
// main (option --init-page).
//
// Une boîte de dialogue bloque la page tant que personne n'y répond. Le
// pont la signale à Claude, qui y répond avec l'outil browser_handle_dialog.
// Ce module :
//   - l'écrit dans le journal du conteneur pont-mcp ;
//   - la ferme avec « Annuler » si elle reste ouverte plus d'une minute
//     (conversation abandonnée, par exemple) : la page ne reste jamais
//     bloquée. « Annuler » ne valide jamais rien (ni paiement, ni
//     suppression).

const DELAI_MS = 60 * 1000;

function dire(texte) {
  const maintenant = new Date().toLocaleString('fr-FR', { timeZone: process.env.TZ || 'Europe/Paris' });
  console.log(`[pont] ${maintenant} ${texte}`);
}

module.exports = {
  default: async ({ page }) => {
    // Chaque conversation de Claude reprend les mêmes onglets : un seul
    // surveillant par onglet suffit.
    if (page.__veilleChromeNasDialogues)
      return;
    page.__veilleChromeNasDialogues = true;

    page.on('dialog', dialog => {
      const type = dialog.type();
      const message = dialog.message().replace(/\s+/g, ' ').slice(0, 200);
      dire(`Boîte de dialogue « ${type} » ouverte : ${message}`);
      const minuteur = setTimeout(() => {
        dialog.dismiss().then(
          () => dire(`⚠️ Boîte de dialogue « ${type} » restée ouverte plus d'une minute : fermée avec « Annuler ».`),
          // Déjà fermée (par Claude ou à la main) : rien à faire.
          () => {});
      }, DELAI_MS);
      // Ce minuteur ne doit pas empêcher le pont de s'arrêter.
      minuteur.unref();
    });
  },
};
