# OptiHoraire pour les appareils Apple

Version native d’OptiHoraire, le générateur d’horaires scolaires, pour
iPhone, iPad, Mac, Apple Watch, Apple TV et Apple Vision Pro. Le moteur de
planification reprend celui de la version de bureau (recherche avec retour
arrière, comparaison de plusieurs horaires, diagnostics) et lit et écrit le
même fichier `donnees.json`.

| Appareil | Ce qu’on y fait |
| --- | --- |
| iPhone, iPhone Duo | Saisie, génération, horaire en semaine ou en liste, export PDF |
| iPad | Même chose, avec une barre latérale |
| Mac | App native, raccourcis clavier (⌘G générer, ⌘N ajouter) |
| Apple Vision Pro | App native, onglets en ornement |
| Apple Watch | Cours en cours ou à venir, journée, choix de l’horaire affiché |
| Apple TV | Consultation à la télécommande, génération |
| Widgets | « Prochain cours » : écran d’accueil, écran verrouillé, StandBy |
| Apple HomeView, CarPlay | Le widget de l’iPhone y apparaît (HomeView n’accepte pas d’apps tierces) |
| Siri, Raccourcis, Spotlight | « Prochain cours dans OptiHoraire », « Cours d’aujourd’hui dans OptiHoraire » |

Les données passent d’un appareil à l’autre par iCloud (stockage clé-valeur).
La copie modifiée le plus récemment l’emporte.

## Structure

```
OptiKit/                 Paquet Swift
  Sources/OptiKit          Moteur : modèles, générateur, évaluation, diagnostics,
                           vérification, format de bureau, stockage
  Sources/OptiInterface    SwiftUI partagé : Store, grille de la semaine, palette
  Tests/OptiKitTests       Tests (Swift Testing)
Apps/
  Studio/                  Écrans d’édition et d’horaire (iPhone, iPad, Mac, Vision Pro)
  iOS/ macOS/ tvOS/ watchOS/ Widgets/   Points d’entrée propres à chaque plateforme
Resources/               Catalogues d’icônes et couleurs (générés par Tools/make_icons.py)
project.yml              Définition du projet Xcode (XcodeGen)
```

Le fichier `.xcodeproj` n’est pas versionné : XcodeGen le produit à partir de
`project.yml`.

## Compiler sans Xcode sous les yeux

Chaque envoi sur GitHub déclenche le flux **Build**, sur un Mac de GitHub
Actions. Il exécute les tests du moteur et compile les apps pour iPhone (avec
la montre), Vision Pro, Mac et Apple TV. Aucun secret n’est nécessaire pour
cette étape.

Pour travailler en local sur un Mac :

```sh
brew install xcodegen
OPTI_TEAM_ID=VOTRE_TEAM_ID xcodegen generate   # l’équipe s’applique à toutes les cibles
open OptiHoraire.xcodeproj
```

Pour envoyer une version depuis Xcode : *Product › Archive* (schéma
**OptiHoraire** avec « Any iOS Device », puis « Any visionOS Device » ; schéma
**OptiHoraireTV** avec « Any tvOS Device »), puis dans l’Organizer
*Distribute App › App Store Connect*.

Le moteur se teste aussi seul : `swift test --package-path OptiKit`.

## Publication sur TestFlight

L’envoi vers App Store Connect passe par le même flux, déclenché à la main.

1. **Identifiant de l’app.** Choisissez un identifiant de paquet qui vous
   appartient (par exemple `ca.votredomaine.optihoraire`). Dans le dépôt GitHub :
   *Settings › Secrets and variables › Actions › Variables*, créez `BUNDLE_ID`.
2. **Fiche App Store Connect.** Dans App Store Connect, *Apps › + › Nouvelle
   app*, avec cet identifiant. Cochez iOS, macOS, tvOS et visionOS : un seul
   achat couvre tous les appareils. L’app de la montre est livrée avec celle de
   l’iPhone.
3. **Clé d’API.** *Utilisateurs et accès › Intégrations › Clés d’API App Store
   Connect*, créez une clé avec le rôle **Admin**. Ce rôle permet à Xcode de
   créer les certificats et profils de distribution gérés dans le nuage.
   Téléchargez le fichier `.p8`.
4. **Secrets GitHub** (*Secrets and variables › Actions › Secrets*) :
   - `ASC_KEY_ID` : identifiant de la clé ;
   - `ASC_ISSUER_ID` : identifiant de l’émetteur, affiché au-dessus de la liste des clés ;
   - `ASC_PRIVATE_KEY` : contenu complet du fichier `.p8` ;
   - `APPLE_TEAM_ID` : identifiant d’équipe à 10 caractères (*Membership* sur developer.apple.com) ;
   - `REVIEW_CONTACT_PHONE` (facultatif) : téléphone du contact de revue, `+1 …`, pour le flux
     *Fiche App Store* (voir `AppStore/README.md`).
5. **Certificat de distribution** (une fois, pour que tout parte seul).
   Xcode écrit dans la signature le nom complet du certificat, accentué
   (« Jérémy »), et App Store Connect le refuse (erreurs 90035 et ITMS-90238).
   La CI re-signe donc chaque app avec une règle qui nomme l’équipe, ce qui
   demande vos certificats :
   - Dans *Xcode › Réglages › Comptes › Gérer les certificats*, ajoutez
     **Apple Distribution** et **Mac Installer Distribution** s’ils manquent.
   - Dans *Trousseau d’accès › Mes certificats*, sélectionnez les deux,
     clic droit › *Exporter 2 éléments…*, format `.p12`, avec un mot de passe.
   - `base64 -i Certificats.p12 | pbcopy`, puis créez le secret
     `DIST_CERT_P12` (collez) et `DIST_CERT_PASSWORD` (le mot de passe).
6. **Lancement.** Onglet *Actions › Build › Run workflow*, cochez « Envoyer sur
   TestFlight ». Chaque plateforme est archivée, exportée, re-signée et
   envoyée. Le numéro de build suit le numéro d’exécution du flux. Avant,
   la CI révoque les certificats de développement « Created via API » que ses
   envois précédents ont créés (les vôtres ne sont pas touchés).

Au premier envoi, Xcode enregistre au besoin les identifiants (app, extension
de widgets, montre), l’App Group et le conteneur iCloud. Installez ensuite
l’app avec TestFlight sur chaque appareil.

### Envoi à la main

Sans les secrets de l’étape 5, rien n’est envoyé : chaque plateforme laisse un
artefact `OptiHoraire-<plateforme>-<n>` dans l’exécution (le numéro de build est
déjà le bon). Sur un Mac qui a les deux certificats :

1. Installez Transporter depuis le Mac App Store.
2. Décompressez l’artefact, puis :
   - iPhone/iPad/Watch, Apple TV, Vision Pro :
     `Tools/resign_ipa.sh chemin/vers/OptiHoraire.ipa`
   - Mac : `Tools/resign_mac.sh chemin/vers/OptiHoraire.pkg`
3. Glissez le fichier du dossier `resigned/` dans Transporter, puis *Livrer*.

## Compatibilité

- iOS et iPadOS 18, macOS 15, watchOS 11, tvOS 18 et visionOS 2 au minimum.
- Pour exploiter tout l’écran intérieur de l’iPhone Duo, l’app doit être
  compilée avec le SDK iOS 27.1 ou plus récent. Le flux utilise la version
  stable la plus récente de Xcode. La mise en page repose sur les classes de
  taille et sur `TabView` en mode barre latérale adaptable : le système passe
  des onglets à la barre latérale quand l’appareil se déplie.
- Apple HomeView n’a ni App Store ni SDK. Les widgets de l’iPhone y sont
  affichés ; c’est le rôle du widget « Prochain cours ».

## Siri

Les intents (`Apps/Intents`) répondent à voix haute sans ouvrir l’app :
« Quel est mon prochain cours dans OptiHoraire », « Mon horaire d’aujourd’hui
dans OptiHoraire ». Ils suivent l’horaire choisi dans l’app (un élève, un
groupe, un enseignant…). App Intents est aussi la voie qu’Apple a ouverte à
Siri AI dans iOS 27.3 (préversion pour les développeurs). Rien n’indique pour
l’instant qu’un HomePod relaie les intents d’une app tierce. Quand Apple le
permettra, les mêmes intents serviront sans changement.

## Icône

La lettre O construite avec un emploi du temps : cinq colonnes, du lundi au
vendredi. Le lundi et le vendredi sont des journées pleines, raccourcies aux
extrémités pour arrondir la lettre ; du mardi au jeudi, un cours le matin et un
l’après-midi, et le milieu de semaine libre forme l’intérieur du O. Seul le
dernier cours du vendredi est rouge. Trois couleurs en aplat, dans la
tradition du graphisme suisse : papier, encre, rouge signal. En sombre, le
papier et l’encre s’inversent. La couleur d’accent de l’app reprend l’encre.

`Tools/make_icons.py` dessine l’icône et écrit tous les catalogues :
- iPhone et iPad en apparences claire, sombre et teintée ;
- Mac (de 16 à 1024 px) ;
- Apple Watch ;
- Vision Pro, en pile de couches pour l’effet de profondeur ;
- Apple TV, en couches et avec les images Top Shelf.

## Échange avec la version de bureau

*Horaire › ⋯ › Exporter pour la version de bureau* produit un `donnees.json`
(schéma 5) avec la grille 2D que la version Python relit. L’import accepte les
schémas 3 à 5. JSON ne conserve pas l’ordre des clés : à l’import, les fiches
sont triées par identifiant.
