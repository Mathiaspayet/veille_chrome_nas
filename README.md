# Chrome sur le NAS, piloté par Claude

Ce projet installe sur le NAS un **navigateur Chrome allumé en permanence**,
que **Claude** peut piloter grâce à un connecteur (le « pont MCP »).

- **Toi**, tu ouvres ce Chrome depuis ton PC, dans un simple onglet, et tu te
  connectes **une seule fois** à tes sites. Le NAS garde tes connexions,
  même après un redémarrage.
- **Claude** (dans une discussion, dans Cowork ou dans une tâche planifiée)
  utilise ensuite ce même Chrome, déjà connecté : il ouvre des pages, les
  lit, clique, remplit des formulaires… **Le paiement reste toujours ton
  travail.**

```
 Ton PC ── https://chrome.… ──────────────────────────────► ┌──── NAS ────┐
                                                            │  chrome-nas │──► sites web
 Claude ── https://mcp-chrome.… ──► portier-mcp ──► pont-mcp ─► (prise 9222)│
                                                            └─────────────┘
```

> **Un conteneur, c'est quoi ?** Un mini-ordinateur isolé, qui tourne à
> l'intérieur du NAS grâce au logiciel **Docker** (sur Synology, il s'appelle
> **Container Manager**). Il contient tout ce dont le programme a besoin,
> donc il n'y a rien à installer à la main.
>
> **Sans SSH :** toutes les commandes passent par le **Planificateur de
> tâches** du Synology. Il exécute le script `chrome-nas.sh`, la
> « télécommande » du projet, qui note tout ce qu'il fait dans
> `donnees/journal.txt`.

---

## Mode opératoire (Synology DSM 7, sans SSH)

Préparé pour un **DS1522+** (AMD Ryzen, 8 Go de RAM, DSM 7.4) : tout est
compatible. Compte environ **30 minutes**. Les noms des menus peuvent varier
légèrement selon la version de DSM.

### Étape 1 : vérifier les prérequis

Tes autres projets (gestion-locative, immo, menus-famille…) tournent déjà
sur le NAS : **Container Manager**, le dossier partagé **`docker`** et
**Watchtower** sont donc en place. Il reste deux vérifications :

1. **Centre de paquets** : vérifie que **Éditeur de texte** est installé.
   Sinon, cherche-le et clique sur **Installer**. Il permet d'ouvrir et de
   modifier les fichiers texte directement sur le NAS.
2. **Container Manager → Conteneur** : la ligne **`watchtower`** doit être
   **en cours d'exécution**. C'est lui qui mettra Chrome à jour tout seul,
   comme tes autres applications.

### Étape 2 : créer le dossier du projet

1. Dans **File Station**, ouvre le dossier **`docker`**.
2. **Créer → Créer un dossier**, nom : **`veille_chrome_nas`** (exactement).
3. **Vérifie l'emplacement** : clic droit sur `veille_chrome_nas` →
   **Propriétés**. L'emplacement doit être **`/volume1/docker/veille_chrome_nas`**.
   S'il est différent (par exemple `/volume2/...`), utilise-le à la place de
   `/volume1/docker/veille_chrome_nas` dans toutes les tâches.

### Étape 3 : créer la tâche « Mettre à jour le projet »

Cette tâche télécharge les fichiers du projet depuis GitHub, sans ZIP à
extraire. Tu la lances **à la demande**, quand une nouveauté le nécessite.
S'il n'y a rien de nouveau, elle ne fait rien : pas de redémarrage, et rien
dans le journal.

1. **Panneau de configuration → Planificateur de tâches**.
2. **Créer → Tâche planifiée → Script défini par l'utilisateur**.
3. Onglet **Général** :
   - Tâche : **`Chrome NAS – Mettre à jour le projet`**
   - Utilisateur : **`root`** (Docker exige les droits d'administrateur)
   - **Activé** : coché
4. Onglet **Programmer** : **Exécuter à la date suivante**, avec la date du
   jour, et **Ne pas répéter**. Cette tâche se lance à la main.
   *(Option : pour que tout s'installe seul, choisis plutôt **Quotidien**,
   de **00:12** à **23:12**, **toutes les heures**.)*
5. Onglet **Paramètres de tâche**, dans la case **Script défini par
   l'utilisateur**, colle exactement cette ligne (elle est longue, c'est
   normal) :

   ```bash
   cd /volume1/docker/veille_chrome_nas && curl -fsSL https://raw.githubusercontent.com/Mathiaspayet/veille_chrome_nas/main/chrome-nas.sh -o chrome-nas.sh.nouveau && mv -f chrome-nas.sh.nouveau chrome-nas.sh && bash chrome-nas.sh mettre-a-jour
   ```

   Elle se place dans le dossier du projet, y télécharge la dernière
   version de la « télécommande » `chrome-nas.sh`, puis la lance pour
   télécharger le reste du projet, sans jamais toucher à tes réglages
   (`reglages.env`) ni à tes données (`donnees/`).
6. **OK**. DSM avertit que la tâche tourne en `root` : confirme (DSM peut
   te demander ton mot de passe DSM).
7. **Lance-la** : sélectionne la tâche, clique sur **Exécuter**, puis confirme.

Le dossier `veille_chrome_nas` se remplit. À ce stade, `donnees/journal.txt`
se termine par `❌ Le fichier reglages.env est introuvable` : **c'est
normal**, on le crée à l'étape suivante.

### Étape 4 : écrire tes réglages

1. Dans le dossier `veille_chrome_nas`, fais un clic droit sur
   **`reglages-exemple.env`** → **Renommer**, puis tape exactement : **`reglages.env`**.
2. Clic droit sur `reglages.env` → **Ouvrir avec Éditeur de texte**.
3. Remplace :
   - `moi` par l'identifiant de ton choix ;
   - `remplace-moi-par-un-long-mot-de-passe` par un **vrai mot de passe**, avec
     **au moins 12 caractères**, uniquement des lettres sans accents, des
     chiffres, `-` ou `_`. Exemple de forme : `Tartine-Velo-Nuage-42`.
4. Enregistre (**Fichier → Enregistrer**) et ferme.

> Cet identifiant et ce mot de passe protègent **l'accès à ton Chrome**. Ce
> ne sont **pas** tes identifiants Leclerc ou autres. Note-les quelque part.

### Étape 5 : créer la tâche « Démarrer »

1. **Panneau de configuration → Planificateur de tâches**.
2. **Créer → Tâche planifiée → Script défini par l'utilisateur**.
3. Onglet **Général** :
   - Tâche : **`Chrome NAS – Démarrer`**
   - Utilisateur : **`root`** (Docker exige les droits d'administrateur)
   - **Activé** : coché
4. Onglet **Programmer** : **Exécuter à la date suivante**, avec la date du jour,
   et **Ne pas répéter**. Cette tâche se lance à la main : les mises à
   jour de Chrome, c'est ton Watchtower qui s'en charge (voir « Au
   quotidien »).
5. Onglet **Paramètres de tâche**, dans la case **Script défini par
   l'utilisateur**, colle exactement cette ligne :

   ```bash
   bash /volume1/docker/veille_chrome_nas/chrome-nas.sh demarrer
   ```

   *(Facultatif : coche « Envoyer les détails de l'exécution par e-mail »,
   option « uniquement en cas d'arrêt anormal », si les notifications par
   e-mail de DSM sont configurées.)*
6. **OK**. DSM avertit que la tâche tourne en `root` : confirme (DSM peut
   te demander ton mot de passe DSM).
7. **Lance-la tout de suite** : sélectionne la tâche, clique sur **Exécuter**,
   puis confirme.

La première fois, la tâche télécharge Chrome et les images du projet
(environ 2 Go). **Compte 5 à 10 minutes.**

### Étape 6 : vérifier que Chrome tourne

1. Dans **File Station**, ouvre `docker/veille_chrome_nas/donnees`, fais un
   clic droit sur **`journal.txt`** → **Ouvrir avec Éditeur de texte**.
2. La dernière ligne doit être :
   `✅ Chrome tourne. Ouvre https://IP-DU-NAS:3001 depuis ton PC.`
   - Une ligne commençant par ❌ explique le problème (voir **Dépannage**).
   - S'il n'y a pas encore de ligne ✅ ni ❌, la tâche travaille encore :
     ferme le journal, attends quelques minutes, rouvre-le.
3. Autre vérification possible : **Container Manager → Conteneur**. La ligne
   **`chrome-nas`** doit être **en cours d'exécution**.

### Étape 7 : ouvrir Chrome depuis ton PC

1. Trouve l'adresse IP du NAS. C'est celle que tu tapes pour ouvrir DSM
   (par exemple `192.168.1.20`), ou dans **Panneau de configuration →
   Réseau → Interface réseau**.
2. Dans ton navigateur habituel, va sur **`https://IP-DU-NAS:3001`**, par
   exemple `https://192.168.1.20:3001`. N'oublie pas le **`https://`**.
3. L'avertissement « Votre connexion n'est pas privée » est **normal** : le
   NAS utilise un certificat « fait maison », sans danger sur ton réseau
   local. Clique sur **Paramètres avancés** → **Continuer vers le site**.
   Sur Firefox : **Avancé** → **Accepter le risque et poursuivre**.
4. Une fenêtre de connexion s'ouvre : saisis l'identifiant et le mot de passe
   de `reglages.env`.
5. Tu vois un Chrome, en français, **qui tourne sur le NAS**. Va sur tes sites
   et connecte-toi, par exemple sur Leclerc Drive. Coche « Rester connecté »
   quand le site le propose.

> La petite barre colorée sur le bord gauche ouvre le menu de la page
> d'accès : plein écran, presse-papiers, etc.

### Étape 8 : regrouper les conteneurs dans l'onglet « Projet »

À faire **une seule fois**, pour une installation neuve comme pour une
installation déjà en service. Ensuite, `chrome-nas`, `pont-mcp` et
`portier-mcp` apparaissent ensemble dans **Container Manager → Projet**, sous
le nom **`veille_chrome_nas`**. Compte 10 minutes, dont quelques-unes sans Chrome.

> **Pourquoi cette étape ?** Pour Docker, les trois conteneurs forment déjà un
> projet. Mais Container Manager n'affiche dans **Projet** que ceux créés dans
> sa propre fenêtre. On retire donc les conteneurs, puis on le laisse les
> recréer. Un conteneur se jette et se refait sans risque : tes connexions, tes
> téléchargements et l'autorisation donnée à Claude sont dans le dossier
> `donnees/`, que cette étape ne touche pas.

**A. Préparer les fichiers** (seulement si l'installation date d'avant le
22 décembre 2026)

1. **Exécute** la tâche « Chrome NAS – Mettre à jour le projet ».
2. Attends 2 minutes, puis ouvre `donnees/journal.txt` : la fin doit afficher
   `✅ Pont MCP et portier démarrés…`, puis `Version du projet installée`.

**B. Retirer les conteneurs**

1. **Planificateur de tâches → Créer → Tâche planifiée → Script défini par
   l'utilisateur**. Tâche : **`Chrome NAS – Arrêter`**, utilisateur **`root`**,
   **Activé** décoché (elle se lance à la main).
2. Onglet **Paramètres de tâche**, colle cette ligne :

   ```bash
   bash /volume1/docker/veille_chrome_nas/chrome-nas.sh arreter
   ```

3. **OK**, puis **Exécuter**. Après une minute, `donnees/journal.txt` doit se
   terminer par `✅ Chrome et le pont sont arrêtés, les conteneurs sont
   retirés…`. Sinon, ne va pas plus loin et montre le journal à Claude.

**C. Créer le projet**

Les libellés marqués (?) n'ont pas pu être vérifiés et peuvent être un peu
différents à l'écran.

1. **Container Manager → Projet → Créer**.
2. **Nom du projet** : **`veille_chrome_nas`**, exactement.
3. **Chemin** : **Définir le chemin** (?), puis choisis le dossier
   `docker/veille_chrome_nas`.
4. Une fenêtre signale qu'un `docker-compose.yml` existe déjà : choisis
   **Utiliser le docker-compose.yml existant** (?).
5. Le contenu du fichier s'affiche : **n'y change rien**. Les mots comme
   `${CHROME_MOT_DE_PASSE…}` sont normaux, Docker les remplace par tes
   réglages. **Suivant**.
6. **Paramètres du portail Web** (?) : **n'active rien**. **Suivant**.
7. Laisse cochée la case qui démarre le projet (?), puis **Effectué**.

**D. Vérifier**

1. **Container Manager → Projet → `veille_chrome_nas`** : les trois conteneurs
   sont en cours d'exécution.
2. Ouvre Chrome comme d'habitude : tu es toujours connecté à tes sites.
3. Si le connecteur « Chrome du NAS » est déjà installé dans Claude,
   demande-lui d'ouvrir une page. Sinon, passe ce point : tu l'installeras
   dans la section « Piloter Chrome depuis Claude ».

**Si quelque chose ne va pas** : **Exécute** la tâche « Démarrer ». Elle remet
les trois conteneurs en marche comme avant, avec les mêmes données.

**Pour réessayer** : refais la partie B, puis la partie C. Si
`veille_chrome_nas` est déjà dans la liste des projets, ne clique pas sur
**Créer** : sélectionne-le, puis **Action → Construire** (?).

> **N'utilise pas « Supprimer » ni « Nettoyer »** sur ce projet : d'après
> Synology, ces boutons effacent aussi des données, et leur effet exact sur le
> dossier `donnees/` n'a pas été vérifié. Pour tout arrêter, **Arrêter** suffit.

**C'est terminé : Chrome est en place.** 🎉 Pour que Claude puisse le
piloter, suis la section « Piloter Chrome depuis Claude : le pont MCP »
plus bas.

---

## Au quotidien

| Je veux… | Comment |
|---|---|
| Utiliser Chrome | `https://IP-DU-NAS:3001` depuis un PC de la maison |
| Redémarrer Chrome | **Container Manager → Conteneur → `chrome-nas` → Action → Redémarrer**. Sans conséquence pour le pont et le portier : Claude retrouve Chrome dès qu'il est prêt. |
| Rouvrir Chrome si j'ai fermé sa fenêtre | Rien à faire : le **veilleur** le relance tout seul en moins d'une minute (sa croix ✕ en haut à droite ferme Chrome en entier) |
| Débloquer Chrome s'il est figé | Rien à faire, normalement : le **veilleur** s'en aperçoit (Chrome ne répond plus), l'arrête de force et le relance, avec ses onglets, en 1 à 2 minutes. S'il n'y arrive pas : **Container Manager → `chrome-nas` → Action → Redémarrer** |
| Mettre à jour Chrome, le pont et le portier | Rien à faire : ton Watchtower (portée `gestion-locative`) vérifie toutes les 5 minutes et installe les nouvelles versions. Celles du pont et du portier sont fabriquées par GitHub à chaque modification du projet. |
| Mettre à jour les fichiers du projet (réglages de Chrome, télécommande…) | **Exécuter** la tâche « Mettre à jour le projet » quand Claude te le signale (sans risque si rien n'a changé) |
| Changer le mot de passe d'accès | Modifie `reglages.env`, puis **Exécuter** la tâche « Démarrer » (les boutons de Container Manager ne lisent pas ce fichier) |
| Arrêter Chrome et le pont (libérer la mémoire) | **Container Manager → Projet → `veille_chrome_nas` → Action → Arrêter**. Pour relancer : **Démarrer**, au même endroit |
| Savoir ce qui s'est passé | Ouvre `donnees/journal.txt` avec l'Éditeur de texte |

- Après un redémarrage (même brutal), Chrome rouvre tout seul ses
  onglets. Tes connexions sont conservées. S'il affiche quand même
  **« Restaurer les pages ? »**, clique sur **Restaurer**.
- Après un redémarrage du NAS, Chrome se relance tout seul.
- Le portier ferme les conversations avec Claude **inactives depuis une
  heure**, pour que le pont ne garde pas de mémoire inutilement. Si tu
  reprends une ancienne conversation, Claude se reconnecte tout seul.
- Quand Watchtower installe une nouvelle version de Chrome (souvent une
  fois par semaine), Chrome redémarre en quelques secondes. Tes connexions
  sont conservées. Si Claude travaillait dans Chrome à ce moment-là, il
  perd la page en cours : redemande-lui simplement.

---

## Option : une adresse du type `https://chrome.….synology.me`

Comme pour tes autres applications, tu peux ouvrir Chrome par un nom de
domaine grâce au **proxy inversé** de DSM. Un proxy inversé est un
« aiguilleur » : il reçoit la visite sur le nom de domaine et la transmet
au bon conteneur. Trois réglages sont **indispensables** pour ce
conteneur-là :

1. **Destination en HTTPS.** Dans **Panneau de configuration → Portail de
   connexion → Avancé → Proxy inversé**, ouvre ta règle (**Modifier**) et
   règle la partie **Destination** ainsi :
   - Protocole : **HTTPS**, et non HTTP (sinon : « 400 Bad Request – The
     plain HTTP request was sent to HTTPS port ») ;
   - Nom d'hôte : **`localhost`** ;
   - Port : **`3001`**.
2. **WebSocket.** Dans l'onglet **En-tête personnalisé**, clique sur
   **Créer → WebSocket**. Sans ces en-têtes, la page s'ouvre mais l'image
   de Chrome ne s'affiche pas : c'est un flux vidéo en continu, qui passe
   par une connexion de type « WebSocket ».
3. **Réseau local uniquement** (sécurité, voir plus bas) :
   - **Portail de connexion → Avancé → Profil de contrôle d'accès →
     Créer**. Nom : `Réseau local uniquement`. Ajoute une règle
     **Autoriser** pour ton réseau, par exemple l'adresse `192.168.1.0`
     avec le masque `255.255.255.0` si l'adresse IP de ton NAS commence par
     `192.168.1.` (adapte si elle commence autrement). Ajoute ensuite une
     règle **Refuser** pour **Tout**.
   - Dans ta règle de proxy inversé, onglet **Général**, choisis ce profil
     dans **Profil de contrôle d'accès**.

**Pourquoi le point 3 ?** Tes autres applications ont leur propre écran de
connexion. Derrière celle-ci, il y a un **navigateur déjà connecté à tes
comptes** (courses, billetterie…), protégé seulement par l'identifiant et
le mot de passe de `reglages.env`. Sans ce profil, n'importe qui sur
Internet qui trouve l'adresse peut tenter sa chance. Et le blocage
automatique de DSM ne protège pas ce mot de passe-là : il ne surveille que
les connexions à DSM lui-même. Avec le profil, le nom de domaine fonctionne
chez toi, mais reste fermé depuis l'extérieur. Pour un accès hors de chez
toi, on passera par un VPN, c'est-à-dire un tunnel privé entre ton
téléphone et ta maison.

---

## Piloter Chrome depuis Claude : le pont MCP

Grâce au **pont MCP**, Claude (dans une discussion, dans Cowork ou dans une
tâche planifiée) peut piloter le Chrome du NAS : ouvrir des pages, les
lire, cliquer, taper du texte. MCP est le langage des connecteurs de
Claude, comme celui de ton appli Menus famille.

```
Claude ──https──► proxy inversé DSM ──► portier ──► pont MCP ──► Chrome du NAS
                  (mcp-chrome.…)        (OAuth)     (Playwright)
```

- Le **pont** (Playwright MCP, de Microsoft) fournit les outils de pilotage.
  Il n'a aucun mot de passe : il n'est joignable que par le portier.
- Le **portier** est la porte d'entrée sécurisée, sur le modèle de Menus
  famille. Pour autoriser Claude, il faut saisir l'identifiant et le mot de
  passe de `reglages.env`. Il se verrouille 15 minutes après 5 essais ratés
  et bloque l'outil dangereux du pont (exécution de code arbitraire).
- Leurs images sont **fabriquées par GitHub** à chaque modification du
  projet. Ton Watchtower installe les nouvelles versions tout seul ; après
  une mise à jour de Chrome, il les rebranche aussi, et Claude reste
  autorisé.

### 1. Les images du projet (rien à faire, normalement)

GitHub fabrique deux images : le pont et le portier. Comme le
dépôt est public, elles sont **publiques d'office** : le NAS les télécharge
sans mot de passe (vérifié à leur première publication). Elles ne
contiennent que le code du projet : tes réglages et tes données restent sur
le NAS.

Si un jour le journal affiche `❌ Impossible de télécharger « pont-mcp »`
alors qu'Internet fonctionne, vérifie leur visibilité sur
<https://github.com/Mathiaspayet?tab=packages> : pour chaque image
(`veille_chrome_nas-pont-mcp` et `veille_chrome_nas-portier`), **Package settings** →
**Danger Zone** → **Change visibility** → **Public**.

### 2. Installer la nouvelle version sur le NAS

**Exécute** la tâche « Chrome NAS – Mettre à jour le projet ». Si tu ne
l'as pas encore, crée-la comme à l'étape 3 du mode opératoire, avec la
ligne :

```bash
cd /volume1/docker/veille_chrome_nas && curl -fsSL https://raw.githubusercontent.com/Mathiaspayet/veille_chrome_nas/main/chrome-nas.sh -o chrome-nas.sh.nouveau && mv -f chrome-nas.sh.nouveau chrome-nas.sh && bash chrome-nas.sh mettre-a-jour
```

La fin du journal doit afficher `✅ Pont MCP et portier démarrés…`.

### 3. Créer l'adresse du pont (proxy inversé)

**Panneau de configuration → Portail de connexion → Avancé → Proxy inversé
→ Créer** :

| Réglage | Valeur |
|---|---|
| Nom du proxy inversé | `mcp-chrome` |
| Source – Protocole | **HTTPS** |
| Source – Nom d'hôte | `mcp-chrome.bignasmathias.synology.me` |
| Source – Port | `443` |
| Destination – Protocole | **HTTP** (attention : différent de la règle de Chrome) |
| Destination – Nom d'hôte | **`127.0.0.1`** |
| Destination – Port | **`8930`** |

- **Pas** d'en-têtes WebSocket et **pas** de profil de contrôle d'accès :
  Claude doit pouvoir joindre cette adresse depuis Internet. C'est le portier
  qui protège.
- Onglet **Paramètres avancés** : si tu y trouves les délais d'expiration
  du proxy, mets celui de **lecture** à **300** secondes (certaines pages
  sont longues à charger).

**Vérification :** ouvre `https://mcp-chrome.bignasmathias.synology.me` dans
ton navigateur. Tu dois voir « Portier du pont MCP – En service ».

### 4. Ajouter le connecteur dans Claude

1. Sur claude.ai : **Paramètres → Connecteurs → Ajouter un connecteur
   personnalisé**, comme pour Menus famille.
2. Nom : `Chrome du NAS`. Adresse :
   **`https://mcp-chrome.bignasmathias.synology.me/mcp`** (avec `/mcp` à la
   fin).
3. Clique sur **Connecter**. La page « Autoriser Claude à piloter le Chrome
   du NAS ? » s'ouvre : saisis l'identifiant et le mot de passe de
   `reglages.env`, puis clique sur **Autoriser**.

### 5. Premier essai

Dans une discussion avec Claude, en activant le connecteur « Chrome du NAS » :

> Avec le connecteur Chrome du NAS, ouvre example.com et dis-moi le titre de la page.

Ouvre `https://chrome.bignasmathias.synology.me` à côté : tu vois Claude
travailler en direct.

### Sécurité du pont

- Claude pourra faire **tout ce que tu peux faire dans ce Chrome**, y compris
  sur les sites où tu es connecté. Garde la règle : **aucune carte bancaire
  enregistrée** dans tes comptes, et c'est toi qui valides les commandes.
- Les pages web peuvent contenir du texte écrit pour tromper une IA.
  Surveille Claude quand il travaille sur des sites que tu ne connais pas.
- Les sites qui refusent les robots (comme Leclerc Drive) refuseront aussi
  Claude : on respecte leur choix.
- **Retirer l'accès à Claude :** supprime le connecteur dans Claude. Pour
  couper **tous** les accès d'un coup : lance la tâche d'arrêt, supprime le
  fichier `donnees/portier/portier.sqlite3`, puis **Exécuter** « Démarrer ».

### Échanger des fichiers avec l'appli gestion-locative

Le pont et l'appli gestion-locative (sur le même NAS) se partagent deux
dossiers de `donnees/`, créés tout seuls par `chrome-nas.sh` :

| Dossier du NAS | Rôle |
|---|---|
| `donnees/chrome/Downloads` | les **téléchargements** de Chrome. Les PDF y sont toujours enregistrés (au lieu d'être affichés), sans question. L'appli gestion-locative les lit (lecture seule) pour y prendre les factures et relevés que Claude a téléchargés. |
| `donnees/a-deposer` | les fichiers que l'appli **prépare** (point trimestriel du comptable). Le pont les voit, en lecture seule, sous `/app/a-deposer/…` : c'est le chemin à donner à l'outil de dépôt de fichiers. |

Côté gestion-locative, ces deux dossiers sont ajoutés à son fichier compose
(voir son mode d'emploi `docs/MCP.md`, section « Chrome du NAS »).

Rien n'est jamais envoyé par l'un dans le dossier de l'autre sans que tu
l'aies demandé à Claude, et tu valides toi-même chaque envoi sur le site.

Quand Claude ouvre l'adresse d'un fichier (un relevé, une facture),
Chrome le télécharge dans `donnees/chrome/Downloads` et l'onglet reste
sur sa page : le portier le dit clairement à Claude (« Téléchargement
lancé »), au lieu de l'erreur « Download is starting » d'avant.

Sur quelques sites, Chrome accepte aussi **plusieurs téléchargements
d'affilée** sans demander (bouton « tout télécharger », plusieurs relevés
à la suite) : Banque Populaire, Google Drive et l'appli gestion-locative
(`gl.bignasmathias.synology.me`). Pour en ajouter un : demande-le à
Claude (c'est la liste `AutomaticDownloadsAllowedForUrls` du fichier
`reglages-chrome/politiques.json`), puis **Exécuter** la tâche « Mettre
à jour le projet ».

### Quand Chrome se fige : les protections (depuis l'incident du 02/12/2026)

Le 02/12/2026, Chrome s'est figé pendant que Claude récupérait des relevés
de banque : la fenêtre était toujours ouverte, mais Chrome ne répondait
plus. Tout est resté bloqué jusqu'à un redémarrage à la main. Depuis :

| Protection | Ce qu'elle fait |
|---|---|
| **Veilleur de Chrome** (conteneur `chrome-nas`) | Toutes les 20 secondes, il vérifie que Chrome est ouvert **et qu'il répond**. Après 3 vérifications ratées de suite (30 à 50 secondes), il l'arrête de force et le relance, avec ses onglets. Ce qui attendait Chrome s'arrête alors par une erreur, au lieu de rester bloqué. Il ne le fait pas plus de 3 fois par heure (ensuite, il te demande de redémarrer `chrome-nas`). Il relance aussi le relais (port 9223) s'il ne répond plus. |
| **Délai des scripts** (portier) | Un script lancé par Claude dans une page (outil `browser_evaluate`) a **30 secondes** au plus pour finir. Au-delà, Claude reçoit « Délai dépassé » et peut continuer avec d'autres actions. Conseil donné à Claude : un document à la fois plutôt qu'une longue boucle. |
| **Délai de chaque action** (portier) | Toute action (cliquer, ouvrir une page…) a **3 minutes** au plus : Claude reçoit ensuite une erreur claire au lieu d'attendre sans fin. Quand une erreur veut dire « Chrome ne répond plus », le portier ajoute ce qu'il faut faire. |
| **Boîtes de dialogue** (pont) | Une alerte ou une question d'un site (« Votre session va expirer ») est notée dans le journal de `pont-mcp`. Claude y répond normalement ; si personne ne le fait pendant 1 minute, le pont la ferme avec **« Annuler »** (jamais « OK » : rien n'est validé à ta place). |
| **Démarrage du pont** | Le pont attend que Chrome **réponde** (jusqu'à 2 minutes, avec des messages clairs) avant de se brancher. |

Où lire ce qui s'est passé : **Container Manager → Conteneur →** (nom) **→ Journal** :

- `chrome-nas` : les messages du veilleur (lignes `veilleur-chrome`). Quand
  il arrête un Chrome figé, il recopie juste avant les dernières lignes du
  journal de Chrome (lignes `[chrome]`) ;
- `portier-mcp` : une ligne par action de Claude, avec sa durée et son
  résultat (`Outil browser_click : ok (0,4 s)`) ;
- `pont-mcp` : le démarrage du pont et les boîtes de dialogue.

Le journal complet de Chrome est dans `donnees/chrome/journaux-chrome` :
un fichier par lancement (les 5 derniers), `chrome-actuel.log` étant celui
en cours. Il est très bavard : c'est surtout utile pour comprendre un
plantage avec l'aide de Claude.

### Mots de passe tapés par le pont, sans que Claude les voie (« secrets »)

Pour un site dont la session expire vite (le fournisseur d'énergie), Claude
peut se connecter seul **sans jamais connaître le mot de passe** :

1. Dans File Station, ouvre `donnees/secrets/secrets.env` (créé par
   `chrome-nas.sh`) avec l'Éditeur de texte, enlève le `#` devant les lignes
   `EDF_…` et remplace les valeurs par ton adresse et ton mot de passe.
2. `donnees/secrets/sites.env` indique **le seul site** où chaque secret peut
   être tapé (`EDF_MOT_DE_PASSE=edf.fr`). Un secret sans site est toujours
   refusé.
3. Redémarre le conteneur **pont-mcp** (Container Manager → Conteneur →
   pont-mcp → Action → Redémarrer) : le pont lit les secrets à son démarrage.

Ensuite, Claude écrit seulement le **nom** (`EDF_MOT_DE_PASSE`) dans le champ ;
le pont tape la vraie valeur, et la remplace par `<secret>EDF_MOT_DE_PASSE</secret>`
dans tout ce qu'il renvoie à Claude. Avant de laisser passer, le **portier**
vérifie que l'onglet est bien sur le site prévu : une page piégée ne peut pas
faire taper ton mot de passe ailleurs.

À savoir : ces fichiers contiennent le mot de passe **en clair sur le NAS**
(comme `reglages.env`) ; ils ne vont jamais sur GitHub (`donnees/` est ignoré).
**Jamais le code de la banque** : elle demande de toute façon une validation
sur ton téléphone.

---

## Sécurité : les règles à respecter

- **N'ouvre jamais ce Chrome sur Internet** : pas de « redirection de port »
  du 3001 sur ta box, et pas de proxy inversé sans le profil « Réseau local
  uniquement » (voir l'option ci-dessus). Ce Chrome est connecté à tes
  comptes : il doit rester sur ton réseau local. Pour y accéder de
  l'extérieur plus tard, on passera par un VPN. (Le pont MCP, lui, est fait
  pour être joignable depuis Internet par Claude : c'est son portier qui le
  protège.)
- Le dossier **`donnees/chrome`** contient tes connexions (cookies). Quiconque
  le récupère peut se faire passer pour toi sur ces sites : ne le partage
  pas. Il n'est jamais envoyé sur GitHub (voir `.gitignore`), tout comme
  `reglages.env` et sa copie `.env`.
- Ce Chrome est réglé pour **ne jamais enregistrer de carte bancaire**
  (fichier `reglages-chrome/politiques.json`). Il peut **retenir un mot de
  passe**, quand tu le lui demandes (« Enregistrer » dans la bulle qui apparaît
  après une connexion) : à réserver aux sites **peu sensibles** dont la
  session expire vite, comme le fournisseur d'énergie. Chrome remplit alors
  le formulaire lui-même et Claude n'a qu'à cliquer sur « Se connecter » :
  **il ne voit jamais le mot de passe**. Pour la **banque**, réponds toujours
  « Jamais » : tu t'y connectes toi-même (validation sur ton téléphone).
  Les mots de passe retenus sont dans `donnees/chrome` (voir le point
  précédent) ; la liste se gère dans Chrome, page `chrome://password-manager`.
- **Le paiement, c'est toi.** Claude peut préparer, mais c'est toi qui valides
  les commandes.
- **Protège ton compte GitHub** avec la double authentification : ce qui
  arrive sur la branche `main` du projet s'installe sur le NAS (les images
  automatiquement, le reste à ta demande).
- Certains sites marchands détectent les robots ou interdisent
  l'automatisation dans leurs conditions d'utilisation. On testera au cas par
  cas.

---

## Dépannage

Commence toujours par lire la fin de **`donnees/journal.txt`**.

| Message ou problème | Solution |
|---|---|
| Pas de fichier `journal.txt` | La tâche n'a pas trouvé le dossier ou le script : vérifie le chemin collé dans la tâche (étape 2, point 3) et que l'utilisateur est bien `root`. |
| `❌ Le fichier reglages.env est introuvable` | Renomme `reglages-exemple.env` en `reglages.env` (étape 4). |
| `❌ Choisis un vrai mot de passe…` / `❌ … ne doit contenir que…` | Corrige `CHROME_MOT_DE_PASSE` dans `reglages.env`, puis relance la tâche. |
| `❌ Docker est introuvable` | Vérifie que **Container Manager** est installé et démarré (Centre de paquets). |
| Chrome n'est jamais mis à jour | **Container Manager → Conteneur** : `watchtower` doit être en cours d'exécution. |
| `⚠️ Téléchargement impossible` | Le NAS n'avait pas Internet à ce moment-là. Ce n'est pas grave si Chrome tournait déjà ; sinon, relance la tâche plus tard. |
| La page `https://IP-DU-NAS:3001` ne répond pas | Attends 1 minute après le démarrage. Vérifie l'IP et le `https://`. Si le pare-feu DSM est activé (**Panneau de configuration → Sécurité → Pare-feu**), autorise le port **3001** pour ton réseau local. |
| Écran noir, ou Chrome qui plante en boucle | Ouvre `docker-compose.yml` avec l'Éditeur de texte et enlève les `#` devant les 2 lignes `security_opt:` et `- seccomp:unconfined`, puis relance la tâche « Démarrer ». |
| `❌ Action inconnue « robot »` | Le robot a été retiré du projet (on passe par le pont MCP) : supprime la tâche « Chrome NAS – Test robot » du Planificateur. |
| Claude : « Couldn't reach the MCP server » | L'adresse doit commencer par `https://` et finir par `/mcp`. Ouvre-la sans `/mcp` dans un navigateur : tu dois voir « Portier du pont MCP ». Sinon, vérifie la règle de proxy inversé (destination **HTTP**, `127.0.0.1`, `8930`). |
| Page d'autorisation : « Trop d'essais ratés » | Le portier est verrouillé 15 minutes après 5 mots de passe faux. Attends, puis réessaie. |
| Claude : `ECONNREFUSED 127.0.0.1:9222` ou `retrieving websocket url` | Chrome était fermé ou figé : le veilleur le relance en 1 à 2 minutes, redemande à Claude. Si ça dure, regarde **Container Manager → `chrome-nas` → Journal** (lignes `veilleur-chrome`) ou redémarre `chrome-nas`. |
| Claude : « Délai dépassé : le script n'a pas fini en 30 s » | Le script de Claude était trop long (ou attendait quelque chose qui n'arrive pas). Demande-lui de découper le travail (un document à la fois). |
| Claude : « Le pont n'a pas répondu en 180 s » | Chrome était sans doute figé : le veilleur le relance. Réessaie 2 minutes plus tard. |
| Journal de `chrome-nas` : `⚠️ … je n'insiste pas` | Chrome s'est figé 3 fois en une heure : redémarre `chrome-nas` (**Action → Redémarrer**), puis regarde avec Claude les fichiers de `donnees/chrome/journaux-chrome`. |
| Claude : « pont_injoignable » | **Container Manager → Conteneur** : `pont-mcp` et `chrome-nas` doivent être en cours d'exécution. Sinon, **Exécuter** « Démarrer ». |
| `❌ Impossible de télécharger « pont-mcp »` (ou portier) | Internet était peut-être coupé : relance « Démarrer » plus tard. Si ça persiste, vérifie que les images sont publiques (pont MCP, point 1). |
| `Fichier .env absent ou incomplet` à la création du projet | Container Manager n'a pas trouvé tes réglages. **Exécute** la tâche « Démarrer » : elle refabrique le fichier `.env` et relance tout. Puis réessaie (étape 8, « Pour réessayer »). Si le message revient, montre-le à Claude. |
| `The container name "/chrome-nas" is already in use` | Les anciens conteneurs sont encore là : refais la partie B de l'étape 8, puis « Pour réessayer ». |
| Le projet a été créé sous un autre nom que `veille_chrome_nas` | Refais les parties B et C de l'étape 8 avec le nom exact. Le projet mal nommé reste dans la liste, vide : ne le démarre plus, et demande à Claude avant de le supprimer. |
| Le port 3001 est déjà utilisé | Change `PORT_CHROME` dans `reglages.env` (par exemple 3005), relance « Démarrer » et utilise ce numéro dans l'adresse. |

---

## Rôle de chaque fichier

```
veille_chrome_nas/
├── .github/workflows/images.yml ← recette de GitHub : tests, puis fabrication des 2 images
├── chrome-nas.sh             ← la « télécommande » appelée par le Planificateur de tâches
├── reglages-exemple.env      ← modèle de réglages, à renommer en reglages.env
├── .env                      ← copie de tes réglages pour Docker et Container Manager, fabriquée par chrome-nas.sh (ne pas modifier)
├── docker-compose.yml        ← décrit les 3 conteneurs (chrome, pont-mcp, portier)
├── reglages-chrome/
│   ├── options-chrome.sh     ← ouvre la « prise » du pont MCP, Chrome en français, journal de Chrome
│   ├── politiques.json       ← rouvre la session, pas de CB enregistrée, téléchargements rangés (plusieurs à la suite sur quelques sites)
│   ├── veilleur-chrome.sh    ← relance Chrome tout seul s'il a été fermé ou s'il est figé
│   └── relais-cdp.sh         ← rend la prise de pilotage accessible au pont (réseau du projet seulement)
├── pont-mcp/
│   ├── Dockerfile            ← recette du pont (Playwright MCP, version fixée)
│   ├── demarrer-pont.sh      ← démarrage du pont (attend que Chrome réponde)
│   ├── relais-cdp.js         ← relais vers la prise de pilotage de Chrome
│   ├── surveiller-dialogues.js ← note les boîtes de dialogue, ferme celles oubliées
│   └── package.json …        ← version exacte de Playwright MCP
├── portier/
│   ├── Dockerfile            ← recette du portier
│   ├── portier.py            ← connexion OAuth, verrouillage, filtre des outils, délais, journal des actions
│   ├── test_portier.py       ← tests automatiques du portier
│   └── requirements.txt      ← bibliothèques Python du portier
└── donnees/                  ← créé au premier démarrage — privé
    ├── chrome/               ← ton profil Chrome (connexions)
    │   ├── Downloads/        ← téléchargements (lus par gestion-locative)
    │   └── journaux-chrome/  ← journal de Chrome, un fichier par lancement
    ├── a-deposer/            ← fichiers préparés par gestion-locative, à déposer sur un site
    ├── secrets/              ← secrets.env (mots de passe tapés par le pont) et sites.env (site de chacun)
    ├── portier/              ← autorisations données à Claude (empreintes)
    └── journal.txt           ← tout ce que font les tâches
```

## Et ensuite ?

Demander à Claude des tâches dans le Chrome du NAS, avec le connecteur
« Chrome du NAS », sur des sites qui acceptent l'automatisation : préparer
une liste, surveiller une page, remplir un formulaire répétitif… Une tâche
planifiée de Cowork peut aussi le faire automatiquement, à heure fixe.
