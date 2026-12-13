<p align="center"><img src="docs/logo.png" width="160" alt="Bar27"></p>

# Bar27

🇬🇧 [English version](README.md)

Gestionnaire de barre des menus pour **macOS 27**, open source (GPLv3) : il masque les icônes
dont vous n'avez pas besoin et les réaffiche d'un clic.

macOS 27 masque **par application** et range lui-même les icônes ; Bar27 ne réordonne pas. Il choisit, app par app, ce qui reste visible.

## Fonctions

- **Bascule en un clic** : un clic sur l'icône Bar27 masque ou affiche les apps rangées dans « Masqué ».
- **Trois sections par app** : Visible, Masqué ou Toujours masqué, avec recherche, tri et déplacement groupé.
- **Affichage à la demande** : clic sur l'icône, survol d'une zone vide de la barre des menus, ou raccourci de votre choix (<kbd>⌃⌥⌘B</kbd> par défaut).
- **Re-masquage automatique** après le délai choisi.
- **Trouver une app masquée au clavier** : <kbd>⌃⌥⌘F</kbd>, quelques lettres, Retour. Cette app seule revient et son menu s'ouvre.
- **Déclencheurs** : afficher une app tant qu'une condition est vraie (sur batterie, batterie faible, sur secteur, écran externe, autre app ouverte).
- **Profils** : plusieurs organisations, changées à la main ou quand un écran externe est branché ou retiré.
- **Masquage natif d'abord** : l'interrupteur par app de macOS quand l'accès complet au disque est accordé, sinon la méthode de secours.
- **Mises à jour automatiques**, signées et notarisées.
- **Français et anglais**, selon la langue du système.
- Open source, sans télémétrie. La recherche de mise à jour est la seule requête réseau.

![L'onglet Apps de la fenêtre Bar27, avec des données de démonstration](docs/screenshots/arrange-window-fr.png)

## Installation

Nécessite **macOS 27**.

**Téléchargement** : récupérez `Bar27-x.y.z.dmg` dans la [dernière version](https://github.com/ATTILA-KRB/bar27/releases/latest), ouvrez-le et glissez Bar27 dans Applications. L'app est signée Developer ID et notarisée par Apple.

**Homebrew** :

```sh
brew trust attila-krb/tap
brew install --cask attila-krb/tap/bar27
```

Homebrew demande d'approuver un tap tiers avant d'installer depuis celui-ci.

Ouvrez ensuite Bar27. Un écran d'accueil demande deux autorisations :

- **Accessibilité** (obligatoire), pour lire les icônes de la barre des menus et relayer les clics.
- **Accès complet au disque** (recommandé), pour utiliser l'interrupteur natif de macOS. Sans lui, Bar27 emploie la méthode de secours.

Bar27 se met à jour seul : il consulte la dernière version une fois par jour et propose de l'installer. Cela se désactive dans l'onglet À propos.

## Utilisation

1. Au premier lancement, la fenêtre Bar27 s'ouvre sur l'onglet **Apps**. Rangez chaque app en Visible, Masqué ou Toujours masqué.
2. Cliquez sur l'icône Bar27 pour afficher ou masquer la section Masqué. Clic droit pour le menu : Tout afficher, Organiser la barre…, Réglages…, Rechercher les mises à jour…
3. L'onglet **Général** regroupe le raccourci, le survol, le délai de re-masquage et l'ouverture à la connexion.
4. Icône introuvable ? Double-cliquez Bar27 dans `/Applications` : la fenêtre se rouvre.

## Questions fréquentes

**Bar27 réordonne-t-il mes icônes ?**
Non. macOS 27 gère l'ordre lui-même ; Bar27 choisit seulement ce qui est masqué.

**Pourquoi demander l'accès complet au disque ?**
macOS range son interrupteur par app dans un fichier de préférences protégé. Avec l'accès complet au disque, Bar27 actionne cet interrupteur, comme le ferait Réglages Système. Il ne lit ni n'écrit rien d'autre avec cette autorisation.

**Peut-on masquer Spotlight et les éléments système ?**
Oui, avec l'option de l'onglet Général. L'interrupteur natif ne les connaît pas : la méthode de secours sert pour eux seuls.

**Et sur macOS 26 ou antérieur ?**
Non, Bar27 vise macOS 27 et son modèle par app.

**Bar27 envoie-t-il des données ?**
Seulement la recherche de mise à jour, une requête vers GitHub. Ni télémétrie ni compte.

**Comment signaler un bug ?**
Menu Bar27 > À propos de Bar27 > Signaler un problème, ou [ouvrez un ticket](https://github.com/ATTILA-KRB/bar27/issues/new/choose) (en anglais de préférence).

## Compiler depuis les sources

```sh
brew install xcodegen
git clone https://github.com/ATTILA-KRB/bar27.git
cd bar27
scripts/install.sh   # build Release signé Developer ID, copié dans /Applications
```

Prérequis : Xcode (SDK macOS 27), [XcodeGen](https://github.com/yonaskolb/XcodeGen) et un certificat **Developer ID** : l'agent système qui gère la barre des menus n'honore l'assertion de secours que pour une app signée Developer ID.

## Développement

```sh
scripts/test.sh                 # tests du cœur + build signé + inventaire d'accessibilité
scripts/build.sh                # build/Bar27.app (Debug, signée Developer ID)
scripts/verify-conceal.sh <id>  # masque une app 3 s, captures dans build/verify/
scripts/release.sh              # tests, notarisation, appcast Sparkle, release GitHub
```

Plan : [`docs/PLAN.md`](docs/PLAN.md) · Mesures : [`docs/SPIKES.md`](docs/SPIKES.md). Le dépôt, le code et les tickets sont en anglais.

## Crédits

Le masquage par assertion « assessment mode » est adapté d'[Ice](https://github.com/jordanbaird/Ice)
(PR #995), de [Barometer](https://github.com/mackid1993/Barometer) et de
[Thaw](https://github.com/thaw-app/Thaw), tous sous GPLv3.

## Licence

[GPLv3](LICENSE)
