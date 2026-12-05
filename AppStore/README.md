# Fiche App Store d’OptiHoraire

Tout ce qu’il faut saisir dans App Store Connect pour publier OptiHoraire 1.0,
écran par écran. Les textes localisés sont dans `metadata/<langue>/`, un
fichier par champ ; `Tools/asc_metadata.py` les envoie par l’API.

| Élément | Valeur |
| --- | --- |
| App Apple ID | 6842629455 |
| Identifiant de paquet | `ca.jeremypichette.optihoraire` (achat universel : iOS, iPadOS, macOS, tvOS, visionOS ; l’app Apple Watch est livrée avec l’app iPhone) |
| Équipe | HG6KM3FS2W, développeur individuel Jérémy Pichette (Québec, Canada) |
| Version | 1.0 |
| Langue principale | Français (Canada) — `fr-CA` |
| Autres langues de la fiche | Anglais (États-Unis) `en-US`, Français (France) `fr-FR`. L’app est offerte en français (langue source) et en anglais américain ; les fiches le disent. |

Limites vérifiées dans l’aide d’App Store Connect (décembre 2026) :
nom 2 à 30 caractères, sous-titre 30, texte promotionnel 170, description
4 000, mots-clés 100 **octets** (UTF-8 : une lettre accentuée compte pour 2),
nouveautés 4 000, notes pour la revue 4 000 octets. Vérification :

```sh
python3 Tools/asc_metadata.py --check
```

Les marqueurs `REMPLACER`, `À DÉFINIR` et `TO DEFINE` signalent ce qui reste
à décider ; le script refuse `--apply` tant qu’il en reste.

---

## 1. Informations sur l’app (*Général › Informations sur l’app*)

Commun à toutes les plateformes.

| Champ | Quoi saisir |
| --- | --- |
| Nom | `metadata/<langue>/name.txt` — « OptiHoraire » (fr-CA, fr-FR) ; en anglais « OptiHoraire: School Timetables », car « OptiHoraire » seul y est déjà pris. Les noms sont uniques dans tout l’App Store : si un autre nom est refusé, garder « OptiHoraire » et ajouter un descripteur. |
| Sous-titre | `subtitle.txt` — « Horaires scolaires et agenda » / « Course planning and agenda » (le nom anglais dit déjà « School Timetables ») |
| Catégorie principale | **Éducation** (correspond à `LSApplicationCategoryType = public.app-category.education` du Mac, exigé pour macOS) |
| Catégorie secondaire | **Productivité** |
| Droits sur le contenu | « Non, l’app ne contient, n’affiche ni n’accède à du contenu de tiers. » Les fichiers .ics et calendriers importés appartiennent à l’utilisateur. |
| Classification par âge | Voir section 3 |
| URL de la politique de confidentialité | `privacy_url.txt` (fr : `confidentialite.html`, en : `privacy.html`) |
| Texte de la politique de confidentialité Apple TV | `privacy_policy_text.txt` (champ exigé parce que l’app a une plateforme tvOS) |
| URL des choix de confidentialité | Laisser vide (aucun choix à offrir : rien n’est collecté) |
| Contrat de licence (EULA) | Laisser le **contrat de licence standard d’Apple** ; aucun contrat personnalisé n’est nécessaire |

## 2. Page de la version (*iOS / macOS / tvOS / visionOS › 1.0*)

À remplir pour **chaque** plateforme (le script le fait pour les quatre).
Apple Watch : section « Apple Watch » de la page iOS (captures seulement).

| Champ | Fichier ou valeur |
| --- | --- |
| Texte promotionnel | `promotional_text.txt` (modifiable sans nouvelle version) |
| Description | `description.txt` — voir « Ajuster la description » plus bas |
| Mots-clés | `keywords.txt` (virgules sans espaces ; le nom de l’app n’y est pas répété) |
| URL d’assistance | `support_url.txt` → `docs/index.html` (fr) ou `docs/en/index.html` (en) publiée. Doit mener à un vrai moyen de contact. |
| URL marketing | `marketing_url.txt` (facultatif ; même page) |
| Nouveautés | `release_notes.txt`. **N’existe pas pour la première version** : le script ne l’envoie que s’il existe une version antérieure sur la plateforme. Gardez le fichier pour la 1.1. |
| Version | 1.0 |
| Droits d’auteur | `metadata/copyright.txt` — « 2026 Jérémy Pichette » (App Store Connect ajoute ©) |
| Build | Choisir le build envoyé par le flux **Build** (TestFlight) |
| Achats intégrés et abonnements | Ajouter les quatre produits d’abonnement à la version (section « Achats intégrés et abonnements ») pour qu’il soit examiné avec elle — voir section 8 |
| Publication | **Manuellement** recommandé pour la 1.0 (vous publiez après l’approbation). Déploiement progressif : sans objet pour la 1.0. |

### Ajuster la description

La description est découpée en blocs stables ; seuls deux blocs dépendent de
la formule commerciale :

- **GRATUIT, PLUS ET PRO** : liste des fonctions gratuites et des
  fonctions de l’abonnement (décision du 4 décembre 2026). Si le partage
  change, ne modifiez que ce bloc. Ne promettez rien que l’app ne fait pas
  (règle 2.3.1) et dites clairement ce qui exige un achat (règle 2.3.2).
  Aucun prix dans la description : l’App Store affiche les prix locaux.
- **ABONNEMENTS** : durées, essai, Partage familial et renouvellement ; gardez les deux liens
  (conditions d’utilisation et confidentialité), attendus par la revue pour
  les abonnements.

Les blocs de fonctions (GÉNÉRER DES HORAIRES, GÉRER MON EMPLOI DU TEMPS, SUR
TOUS VOS APPAREILS) décrivent l’app telle qu’elle est dans le code ; si une
fonction devient payante, il suffit de l’indiquer dans le bloc formule, sans
toucher aux autres.

### Captures d’écran exigées (1 à 10 par taille, PNG ou JPEG sans transparence)

| Appareil | Taille exigée | Pixels |
| --- | --- | --- |
| iPhone | iPhone à Dynamic Island, écran moyen (6,3 po) | 1179 × 2556 ou 1206 × 2622 (portrait) |
| iPhone (facultatif) | Dynamic Island, grand écran (6,9 po) | 1320 × 2868, 1290 × 2796 ou 1260 × 2736 |
| iPhone Duo | Exigé à partir d’avril 2027 pour les apps compilées avec le SDK iOS 27.1 ou plus récent | extérieur 1398 × 2034, intérieur 2007 × 2853 |
| iPad | 13 po | 2064 × 2752 ou 2048 × 2732 |
| Mac | 16:10 | 2880 × 1800 (ou 2560 × 1600, 1440 × 900, 1280 × 800) |
| Apple TV | 16:9 | 3840 × 2160 ou 1920 × 1080 |
| Apple Vision Pro | — | 3840 × 2160 |
| Apple Watch | une taille pour toutes les langues | ex. 422 × 514 (Ultra 3), 416 × 496 (Series 10/11) |

Montrez l’app réelle (règle 2.3.3). Suggestion d’ordre : 1) horaire généré
en semaine, 2) emploi du temps avec chevauchements, 3) génération et
priorités, 4) saisie des cours, 5) Apple Watch / widget.

**Production automatique.** Le flux GitHub « Captures App Store »
(`.github/workflows/screenshots.yml`, lancement manuel) produit tout le jeu
**deux fois** : en français (`fr-CA`, `-testLanguage fr -testRegion CA`) et en
anglais américain (`en-US`, `-testLanguage en -testRegion US`). Dans chaque
langue, l’interface suit les String Catalogs et les données d’exemple suivent
la langue de l’app : cégep québécois en français, *college* nord-américain en
anglais (`Dataset.localizedSample()` dans `OptiKit/Sources/OptiKit/SampleData.swift`,
emploi du temps personnel dans `Apps/Studio/ScreenshotSupport.swift`).
L’Apple TV et l’Apple Watch reçoivent la bibliothèque d’exemple produite sur
iPhone dans la même langue. Résultat : l’artifact `captures-app-store`, un
dossier par langue puis par appareil, déjà aux tailles du tableau :

```
captures-app-store/
  fr-CA/iPhone 6,9 po/  iPhone 6,3 po/  iPad 13 po/  Apple Vision Pro/  Apple TV/  Apple Watch/  Mac/
  en-US/iPhone 6,9 po/  …
```

Téléverser `fr-CA/…` dans la fiche fr-CA (et fr-FR, qui reprend les captures
françaises) et `en-US/…` dans la fiche en-US. Les tests UI
(`Apps/UITests/ScreenshotTests.swift`) trouvent les boutons par leurs
identifiants d’accessibilité (`ScreenshotID`, jamais traduits), donc
fonctionnent dans les deux langues.

## 3. Classification par âge (*Informations sur l’app › Classification par âge*)

Questionnaire 2025 et suivants. Réponses, dans l’ordre des écrans :

**Contrôles intégrés et fonctionnalités**

| Question | Réponse | Pourquoi |
| --- | --- | --- |
| Contrôle parental | Non | |
| Vérification de l’âge (*Age Assurance*) | Non | |
| Accès Web non restreint | Non | Aucun navigateur intégré |
| Contenu généré par les utilisateurs | Non | Les données saisies restent privées, jamais partagées avec d’autres utilisateurs |
| Réseaux sociaux | Non | |
| Messagerie et clavardage | Non | |
| Partage de la position | Non | |
| Publicité | Non | |

**Thèmes pour adultes** — Grossièretés ou humour cru ; Horreur ou peur ;
Alcool, tabac ou drogues ; Rencontres : **Aucun / Non**.

**Médical ou bien-être** — Informations médicales : **Aucune** ; Santé ou
bien-être : **Non**.

**Sexualité ou nudité** — les trois questions : **Aucune**.

**Violence** — dessins animés ou fantastique, réaliste, prolongée ou
sadique, armes : **Aucune**.

**Activités de hasard** — Jeux d’argent : **Non** ; Jeux d’argent simulés :
**Aucun** ; Concours : **Aucun** ; Coffres à butin : **Non**.

**Catégories d’âge et dérogation** — **Sans objet** (ni « Conçu pour les
enfants », ni classement supérieur). URL d’aptitude selon l’âge : vide.

Résultat attendu : **4+** partout (aucune valeur régionale particulière).

## 4. Confidentialité de l’app (*Confidentialité de l’app*)

1. URL de la politique : la même que ci-dessus.
2. « Collectez-vous des données à partir de cette app ? » → **Non, nous ne
   collectons pas de données à partir de cette app.**
3. Publier. L’étiquette affichera **« Aucune donnée collectée »**.

Justification (définition d’Apple : « collecter » = transmettre des données
hors de l’appareil d’une façon qui permet au développeur ou à ses partenaires
d’y accéder au-delà du traitement immédiat) :

- aucun code réseau dans l’app (pas d’`URLSession`, aucune trousse tierce,
  aucune analyse ni rapport de plantage tiers) ;
- les données (`Library`) sont enregistrées dans le conteneur de l’App Group
  et copiées dans le stockage clé-valeur iCloud (`NSUbiquitousKeyValueStore`)
  du compte de l’utilisateur ; le développeur n’y a pas accès. À noter : c’est
  toute la bibliothèque (cours, élèves, événements) qui est copiée, pas
  seulement des préférences ; la politique de confidentialité le dit ;
- calendriers : lecture seule, à la demande, copie locale des événements ;
- abonnements : StoreKit, paiement traité par Apple. Apple précise que le
  développeur n’a pas à déclarer les données collectées par Apple.

À revoir si une version future ajoute un serveur (validation des reçus,
App Store Server Notifications), une trousse d’analyse ou des rapports de
plantage tiers.

## 5. Accessibilité (*Accessibilité de l’app* — étiquettes d’accessibilité)

Facultatif pour l’instant (Apple prévoit de l’exiger plus tard). On ne peut
**publier** les déclarations d’un appareil qu’une fois une version en ligne :
remplissez-les en brouillon, publiez après la sortie. Une fonction ne se
déclare que si **toutes les tâches courantes** (premier lancement, réglages,
saisie, génération, import, achat de l’abonnement) se font avec elle.

| Fonction | iPhone | iPad | Mac | Apple Watch | Apple TV | Vision Pro |
| --- | --- | --- | --- | --- | --- | --- |
| VoiceOver | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier |
| Contrôle vocal | à vérifier | à vérifier | à vérifier | n/a | n/a | à vérifier |
| Texte plus grand | à vérifier | à vérifier | n/a | à vérifier | à vérifier | à vérifier |
| Interface sombre | **oui** (couleurs système, icône sombre) | **oui** | **oui** | **oui** | **oui** (`UIUserInterfaceStyle Automatic`) | à vérifier |
| Différencier sans couleur | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier |
| Contraste suffisant | **oui** (mesuré) | **oui** (mesuré) | **oui** (mesuré) | **oui** (mesuré) | à vérifier | à vérifier |
| Réduire les animations | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier | à vérifier |
| Sous-titres | **Non** (aucun contenu vidéo ou audio) | Non | Non | Non | Non | Non |
| Audiodescription | **Non** (sans objet) | Non | Non | Non | Non | Non |

Ce que le code prend déjà en charge (au 4 décembre 2026, passe
d’accessibilité en cours) : libellés VoiceOver des cases de la grille,
en-têtes de jours, rotor « Chevauchements », actions VoiceOver pour la grille
des disponibilités, `accessibilityInputLabels` (Contrôle vocal) sur les
actions principales, `@ScaledMetric` et bascule verticale aux tailles
d’accessibilité dans plusieurs écrans, contours avec « Différencier sans
couleur » / « Augmenter le contraste » dans la grille des disponibilités,
fondus avec « Réduire les animations ».

À vérifier sur appareil avant de cocher « oui » :
- VoiceOver : parcours complet (choix du mode, saisie d’un cours, génération,
  import .ics et Calendrier, résolution d’un conflit, réglages, écran
  d’abonnement) sur chaque appareil ; Apple TV et Apple Watch compris.
- Texte plus grand : AX5 sur iPhone/iPad, aucune information vitale tronquée
  (grille de la semaine, widget, montre).
- Contraste : mesuré le 5 décembre 2026 (formule WCAG 2.x), en clair, en
  sombre et avec « Augmenter le contraste ». Les 8 couleurs de cours servent
  de marques (pastilles, filets, pictogrammes), jamais de texte : minimum
  3,83:1 sur fond groupé clair (sarcelle), exigé 3:1. Texte des blocs teintés :
  minimum 9,51:1 ; texte secondaire (`Palette.secondaryText`) sur bloc teinté :
  minimum 5,77:1 ; rouge de signal en texte : minimum 5,37:1 ; exigé 4,5:1.
  Apple Watch (lavis de couleur à 35 % sur noir) : texte 12:1, secondaire
  5,4:1, pictogrammes 4:1. Reste à voir : Apple TV et le verre de Vision Pro,
  dont le fond varie avec la pièce.
- Contrôle vocal : chaque bouton atteignable par son nom ou par « Afficher
  les numéros ».
- Réduire les animations : aucune translation restante.

URL d’accessibilité (facultative) : `docs/accessibilite.html`. L’API n’accepte qu’une adresse pour toutes les langues (attribut `accessibilityUrl` de l’app) ; la page française mène à `docs/en/accessibility.html` par son sélecteur de langue.

## 6. Prix et disponibilité

| Champ | Valeur |
| --- | --- |
| Prix de l’app | **Gratuit** (le revenu vient de l’abonnement) |
| Disponibilité | Tous les pays **sauf les 27 de l’Union européenne** (décision du 5 décembre 2026 : pas de statut de commerçant DSA). À décocher dans *Prix et disponibilité* de l’app **et** dans la disponibilité de chacun des quatre abonnements. Les scripts ne touchent pas à une disponibilité déjà réglée : les relancer ne remet pas l’UE. |
| Précommande | Non |
| Achat universel | Oui (même identifiant de paquet sur toutes les plateformes) |
| Apple Silicon Mac (app iPhone/iPad sur Mac) | Sans objet : l’app Mac est native (`SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO`) |
| Vision Pro « conçue pour iPhone/iPad » | Sans objet : l’app visionOS est native |
| Apple School Manager / Apple Business | Possible pour l’abonnement (achats multipostes activés par défaut) |

## 7. Conformité de l’app (*Conformité de l’app*)

- **Exportation** : `ITSAppUsesNonExemptEncryption = false` est déjà dans les
  Info.plist iOS, macOS et tvOS ; aucune question ne sera posée au dépôt des
  builds. L’app n’utilise que le chiffrement fourni par le système (iCloud,
  HTTPS d’Apple).
- **Loi sur les services numériques de l’UE (DSA)** : déclarer le statut de
  commerçant (*Business › Accords › Conformité*, ou par app dans
  *Conformité de l’app*). **Avec un abonnement payant, l’app est une activité
  commerciale : le statut de commerçant (trader) s’applique** si l’app est
  offerte dans l’UE. Il faut alors une adresse (ou case postale), un
  téléphone et un courriel affichés sur la fiche dans l’UE, vérifiés par
  Apple (document justificatif). Autre option : ne pas distribuer dans l’UE.
- **Réglementation régionale** : rien d’autre (ni jeu, ni prêt, ni santé).

## 8. Abonnements (*Monétisation › Abonnements*)

> **Version 1.0 : vente désactivée.** Sans inscription aux fichiers de la TPS/TVH et de
> la TVQ, l’accord « Apps payantes » ne peut pas être activé. La 1.0 sort donc gratuite :
> `SubscriptionSales.isEnabled = false` (`Apps/Studio/Subscription/Entitlements.swift`)
> ouvre tout à tous, sans écran d’offre ni appel à StoreKit, et la fiche, les notes de
> revue et les pages Web ne parlent plus d’abonnement. Les abonnements restent configurés
> dans App Store Connect, retirés de la vente et hors de la soumission. Pour les vendre
> (1.1 ou après) : activer l’accord, remettre `isEnabled` à `true`, rétablir les blocs
> « GRATUIT, PLUS ET PRO » et « ABONNEMENTS » de la description (historique Git) et
> joindre les abonnements à la soumission.

Décisions (4 décembre 2026) : deux niveaux dès la 1.0, dans un seul groupe.

| Gratuit | OptiHoraire Plus | OptiHoraire Pro |
| --- | --- | --- |
| Consultation partout : semaine, widgets, Apple Watch, Apple TV, Siri | Tout le gratuit | Tout Plus |
| Synchronisation iCloud | Emploi du temps complet : calendriers de l’appareil | Planification sans limite de cours |
| Rappels avant les cours | Plusieurs calendriers importés | Scénarios d’horaire (comparaison, séances verrouillées) |
| Emploi du temps de base : événements saisis à la main, un calendrier .ics importé, chevauchements | Ajout de l’horaire généré à l’emploi du temps | |
| Planification jusqu’à 10 cours | Devoirs et examens (rappels, widget « À remettre ») | |
| | Activité en direct (iPhone) | |
| | Planification jusqu’à 40 cours | |

Ces limites sont à implémenter dans le code (StoreKit), sur toutes les
plateformes où l’app existe (règle 3.1.2(a) : l’abonnement doit fonctionner
sur tous les appareils de l’utilisateur). Ne mentionnez sur la fiche aucune
fonction qui n’existe pas encore.

### Groupe d’abonnements

| Champ | Valeur |
| --- | --- |
| Nom de référence (interne, 64 car.) | `OptiHoraire` |
| Nom affiché du groupe (localisé) | fr-CA, fr-FR, en-US : « OptiHoraire » (sans balises ni caractères spéciaux) |
| Nom de l’app affiché | Nom de l’app |

### Niveaux

Un seul groupe : l’utilisateur ne peut pas être abonné à Plus et à Pro en
même temps (règle 3.1.2(b)). Niveau 1 = le plus complet.

| Niveau | Nom de référence | ID de produit (définitif) | Durée |
| --- | --- | --- | --- |
| 1 | Pro mensuel | `ca.jeremypichette.optihoraire.pro.monthly` | 1 mois |
| 1 | Pro annuel | `ca.jeremypichette.optihoraire.pro.yearly` | 1 an |
| 2 | Plus mensuel | `ca.jeremypichette.optihoraire.plus.monthly` | 1 mois |
| 2 | Plus annuel | `ca.jeremypichette.optihoraire.plus.yearly` | 1 an |

Plus → Pro : surclassement immédiat, avec remboursement au prorata par
Apple. Pro → Plus : déclassement à la fin de la période. Mensuel ↔ annuel
au même niveau : changement à la fin de la période.

### Prix, essai et Partage familial

| Produit | Prix de référence (Canada) | Offre de lancement | Partage familial |
| --- | --- | --- | --- |
| Plus mensuel | 1,99 $ CA / mois | Gratuit, 2 semaines | **Activé** |
| Plus annuel | 12,99 $ CA / an | Gratuit, 2 semaines | **Activé** |
| Pro mensuel | 6,99 $ CA / mois | Gratuit, 2 semaines | **Désactivé** |
| Pro annuel | 49,99 $ CA / an | Gratuit, 2 semaines | **Désactivé** |

Prix **à confirmer dans App Store Connect** : *Abonnement › Prix de
l’abonnement*, pays de référence Canada, conversion automatique ailleurs.
Puis *Offres de lancement › Gratuit, 2 semaines*, tous les pays, nouveaux
abonnés. L’activation du Partage familial est irréversible ; Pro reste
désactivé. Aucun prix dans la description : l’App Store affiche les prix
locaux. Durées offertes par Apple : 1 semaine, 1, 2, 3 ou 6 mois, 1 an ; la
durée ne change plus après la revue.

### Textes de présentation (localisés)

Nom affiché : 2 à 30 caractères ; description : 45 caractères au plus.

| Langue | Produit | Nom affiché | Description (≤ 45) |
| --- | --- | --- | --- |
| fr-CA, fr-FR | Plus mensuel | OptiHoraire Plus (mensuel) | Emploi du temps, devoirs, 40 cours (34) |
| fr-CA, fr-FR | Plus annuel | OptiHoraire Plus (annuel) | Emploi du temps, devoirs, 40 cours (34) |
| fr-CA, fr-FR | Pro mensuel | OptiHoraire Pro (mensuel) | Tout Plus, planification illimitée, scénarios (45) |
| fr-CA, fr-FR | Pro annuel | OptiHoraire Pro (annuel) | Tout Plus, planification illimitée, scénarios (45) |
| en-US | Plus monthly | OptiHoraire Plus Monthly | Full agenda, assignments, 40 courses (36) |
| en-US | Plus yearly | OptiHoraire Plus Yearly | Full agenda, assignments, 40 courses (36) |
| en-US | Pro monthly | OptiHoraire Pro Monthly | All of Plus, unlimited planning, scenarios (42) |
| en-US | Pro yearly | OptiHoraire Pro Yearly | All of Plus, unlimited planning, scenarios (42) |

(Nombre de caractères entre parenthèses, à ne pas saisir.)

### Pour la revue de chaque abonnement

- Capture de l’écran d’abonnement (taille iPhone ou iPad ; sert à la revue seulement).
- Notes, en anglais (l’équipe de revue lit l’anglais) ; Plus : « Unlocks importing
  device calendars, several imported calendars, adding the generated schedule to
  the agenda, assignments and exams with their reminders, the Live Activity on
  iPhone, and planning with up to 40 courses. 14-day free trial. Testable in
  sandbox. Subscription screen: Settings › Subscription › “Explore Plus and Pro”
  (French: Réglages › Abonnement › “Découvrir Plus et Pro”). »
- Pro : « Everything in Plus, plus unlimited planning and schedule scenarios
  (compare scenarios, lock sessions). 14-day free trial. Testable in sandbox.
  Subscription screen: Settings › Subscription › “Explore Plus and Pro”
  (French: Réglages › Abonnement › “Découvrir Plus et Pro”). »
  (`Tools/asc_subscriptions.py` les envoie.)
- Lier les quatre produits à la version 1.0 avant d’envoyer à la revue.

### Informations exigées (règle 3.1.2(c) et annexe 2 du contrat de licence)

**Dans l’app**, sur l’écran d’abonnement, avant l’achat (à implémenter ; ce
n’est pas encore dans le code) :
- ce que l’abonnement débloque, concrètement ;
- le titre de l’abonnement, sa durée et son prix (prix par période, tiré de
  StoreKit, pas codé en dur) ;
- le renouvellement automatique et la façon d’annuler ;
- un lien vers les **Conditions d’utilisation** (EULA standard d’Apple :
  `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`) et
  vers la **politique de confidentialité** ;
- un bouton « Restaurer les achats ».
`SubscriptionStoreView` (StoreKit, iOS 17+ / macOS 14+ / tvOS 17+ /
watchOS 10+ / visionOS 1+) affiche la plupart de ces éléments ; ajouter les
liens avec `.subscriptionStorePolicyDestination` ou
`.storeButton(.visible, for: .policies)`.

**Sur la fiche** : bloc ABONNEMENTS de la description (durées, renouvellement,
annulation, liens) — déjà rédigé —, et le contrat de licence standard laissé
en place dans les informations de l’app.

**Mention « Achats intégrés »** : App Store Connect l’ajoute d’office sous le
bouton Obtenir dès qu’un abonnement est approuvé ; rien à saisir. Les
abonnements peuvent aussi être mis en avant sur la fiche (image 1024 × 1024
px, facultative).

## 9. Promotions

Textes prêts à coller dans `AppStore/promotions/` ; `python3
Tools/asc_metadata.py --check` en vérifie les longueurs. Sources : aide
d’App Store Connect et pages *App Store › In-App Events*, consultées le
4 décembre 2026. Les prix réduits sont indiqués « environ » : choisissez le
palier le plus proche dans App Store Connect. Aucune de ces offres n’existe
tant que l’app n’est pas **en vente** (codes d’offre) et les abonnements
**approuvés** (reconquête).

### 9.1 Offres de lancement

Essai gratuit de 14 jours (*Gratuit, 2 semaines*) sur les quatre produits,
nouveaux abonnés seulement — voir section 8. Un client n’y a droit qu’une fois
par groupe d’abonnements.

### 9.2 Codes promotionnels ou codes d’offre ?

| Outil | État en décembre 2026 (source Apple) | Utile pour OptiHoraire ? |
| --- | --- | --- |
| **Codes promotionnels de l’app** (*Codes promotionnels › Codes promotionnels de l’app*) | Toujours offerts. Jusqu’à 100 codes par version et par plateforme, valides 4 semaines, à usage unique. Pour une app multiplateforme, l’échange se fait sur un appareil iOS. | **Non** : l’app est gratuite, un code de téléchargement n’apporte rien. |
| **Codes promotionnels d’achats intégrés** | **Retirés** : depuis le **26 mars 2026**, on ne peut plus en créer (annonce Apple du 29 octobre 2025). Les codes déjà créés restent valides jusqu’à leur expiration. | Non (n’existent plus). |
| **Codes d’offre** (*Abonnements › [produit] › Codes d’offre*) | Remplacent les codes promotionnels d’achats intégrés ; couvrent tous les types d’achats intégrés. | **Oui** : campagnes, et abonnements offerts aux testeurs, journalistes et écoles. |

Pour **offrir** un abonnement (journaliste, école partenaire, testeur hors
TestFlight) : créez un code d’offre de type **Gratuit**, en **décochant le
renouvellement automatique** (essai sans engagement), admissibilité
« nouveaux » et « expirés », avec des **codes à usage unique**. Les testeurs
TestFlight n’en ont pas besoin : leurs achats passent par le bac à sable
(à confirmer dans la documentation TestFlight).

**Limites des codes d’offre** (aide Apple, « Set up offer codes ») :
- 1 000 000 de codes par app et par trimestre, tous produits confondus ;
- 10 offres actives au plus par produit d’abonnement ;
- codes à usage unique : lots de 500 à 25 000, expiration au plus 6 mois ;
  échange dans App Store › compte › « Utiliser une carte-cadeau ou un code »,
  ou dans l’app (StoreKit) ;
- codes personnalisés (ex. `RENTREE2027`) : jusqu’à 64 caractères sans
  caractères spéciaux, jusqu’à 25 000 échanges par lot, expiration facultative
  (6 mois au plus) ; échange **dans l’app** (StoreKit) ou par le **lien
  d’échange** copié depuis la fiche de l’offre ; non modifiables après
  création ;
- un code par client et par offre ; une offre ne se modifie pas et sa
  désactivation est irréversible ; un code peut mettre jusqu’à une heure à
  devenir actif ;
- admissibilité : nouveaux abonnés, abonnés actifs (y compris en période de
  grâce), abonnés expirés ; choix de l’interaction avec l’essai gratuit.

Étapes (rôle Admin, App Manager ou Marketing) : *Apps › OptiHoraire ›
Monétisation › Abonnements › groupe OptiHoraire › [produit] › Codes
d’offre › Créer*, puis nom de référence, renouvellement, admissibilité,
interaction avec l’offre de lancement, pays, type (*Paiement à
l’utilisation*, *Paiement initial* ou *Gratuit*), durée et prix ; ensuite
*Créer des codes* (à usage unique ou personnalisés) et télécharger le
`.csv` ou copier le lien d’échange.

À coder dans l’app : la feuille d’échange de StoreKit
(`offerCodeRedemption(isPresented:)`, iOS 16.3+/macOS 15+/visionOS 1+) dans
l’écran d’abonnement, pour les codes personnalisés.

#### Campagnes prévues

| Fichier | Offre | Produit | Admissibilité | Type | Codes | Diffusion |
| --- | --- | --- | --- | --- | --- | --- |
| `codes/plus-annuel-rentree/` | Plus annuel −50 % la 1re année | `plus.yearly` | nouveaux, expirés | Paiement initial, 1 an | personnalisé `RENTREE2027` (mi-août → 30 sept.), puis `HIVER2028` (janvier) | associations étudiantes, cégeps, réseaux sociaux |
| `codes/pro-enseignants/` | Pro 1 mois gratuit pour les enseignants | `pro.monthly` | nouveaux, expirés | Gratuit, 1 mois | à usage unique (un par enseignant) | directions, conseillers pédagogiques, associations d’enseignants |

Chaque dossier contient `offre.txt` (réglages) et le courriel prêt à
envoyer (`fr-CA.txt`, `en-US.txt`). Le statut d’enseignant ne se vérifie pas
dans l’App Store : d’où les codes à usage unique remis par l’établissement.

### 9.3 Offres de reconquête (*win-back*)

Montrées aux anciens abonnés dans la page « Abonnements » de leur compte
(iOS 14.3+, macOS 14+), dans une feuille de l’app (iOS 18+, macOS 15+ ; à
coder avec StoreKit) et sur l’App Store si elles sont mises en avant
(iOS/iPadOS 18+, macOS 15+). Réglages définis dans
`promotions/reconquete/pro.txt` et `plus.txt`.

Limites (aide Apple) : 350 offres par produit, 5 actives par pays et par
produit ; durée minimale 3 jours, début au plus tôt le lendemain ; durée
payée minimale de 1 à 24 mois ou 3 à 5 ans ; temps depuis le dernier
abonnement de 1 à 24 mois (min. et max.) ; délai entre deux offres de 2 à
24 mois (facultatif) ; nom de référence, identifiant et prix non
modifiables. La mise en avant exige une image d’abonnement approuvée,
différente de l’icône et des captures, et **remplace** les achats intégrés
mis en avant dans ce pays.

| Produit | Offre | Depuis le départ | Périodes |
| --- | --- | --- | --- |
| Pro mensuel | 1 mois à environ −50 % | 2 à 12 mois | 1er août – 30 sept. ; 1er déc. – 31 janv. |
| Pro annuel | 1 an à environ −30 % | 2 à 12 mois | 1er août – 30 sept. |
| Plus mensuel | 1 mois à environ −50 % | 2 à 12 mois | 15 août – 30 sept. ; 2 – 31 janv. |
| Plus annuel | 1 an à environ −30 % | 2 à 12 mois | 15 août – 30 sept. |

Programmez-les **avant chaque session** (fin juillet et fin novembre) : les
planificateurs reviennent quand ils bâtissent l’horaire suivant.

### 9.4 Achats intégrés mis en avant sur la fiche

Jusqu’à 20 achats intégrés mis en avant sur la fiche (iOS 11+). Chacun exige
une **image promotionnelle** 1024 × 1024 px, JPG ou PNG, 72 ppp, RVB, à plat,
sans coins arrondis, différente de l’icône. Le nom et la description affichés
sont ceux du produit (`promotions/abonnements/<produit>/<langue>/`, 30 et
45 caractères au plus).

Ordre conseillé : 1) Plus annuel, 2) Pro annuel, 3) Plus mensuel,
4) Pro mensuel. Réglage : *Monétisation › Promotions sur l’App Store*
(l’ordre et la visibilité se règlent par appareil). L’app doit gérer un achat
lancé depuis l’App Store (`PurchaseIntent.intents` de StoreKit 2) — à coder.

Images : fond papier #F2EFE8, la grille de la semaine en encre, un seul bloc
rouge ; « Plus » montre l’emploi du temps, « Pro » la grille de
planification. Pas de texte ni de prix dans l’image.

### 9.5 Événements intégrés (*In-App Events*)

Règles Apple : nom 30 caractères (casse de titre), description courte 50,
description longue 120 ; nom de référence interne ; badge (Challenge,
Competition, Live Event, Major Update, New Season, Premiere, Special Event) ;
durée maximale 31 jours ; promotion jusqu’à 14 jours avant le début ;
10 événements publiés et 15 approuvés au plus ; soumis à la revue
indépendamment d’une version ; **aucun prix** dans les textes ; pas de texte
ni de logo dans les visuels.

**Attention** : Apple écarte les simples promotions de prix et la publicité
générale. Un événement doit correspondre à un moment réel dans l’app.
Le plus sûr : faire coïncider chaque événement avec une mise à jour
(badge **Major Update**) ou un contenu de saison réellement offert. Sinon,
utilisez seulement le texte promotionnel (9.6).

| Champ | Rentrée d’automne | Session d’hiver |
| --- | --- | --- |
| Fichiers | `evenements/rentree-automne/` | `evenements/session-hiver/` |
| Nom fr-CA / en-US | Rentrée d’automne / Fall Back to School | Session d’hiver / Winter Term |
| Badge | Special Event (ou Major Update avec une version) | Special Event (ou Major Update) |
| Promotion | 1er août | 20 décembre |
| Début – fin | 15 août – 14 septembre (31 jours) | 3 janvier – 2 février (31 jours) |
| Objectif | Attirer de nouveaux utilisateurs | Ramener les utilisateurs inactifs |
| Priorité | Élevée | Normale |
| Achat requis | Non | Non |
| Lien profond | Aucun pour l’instant (l’app n’a ni lien universel ni schéma d’URL) : l’événement ouvre l’app | idem |
| Carte (16:9) | 1920 × 1080 à 3840 × 2160, image ou vidéo 30/60 i/s, ≤ 500 Mo | idem |
| Page de détails (9:16) | 1080 × 1920 à 2160 × 3840 | idem |

Visuels : grille de la semaine sur papier, sans texte ; l’automne avec le bloc
rouge en début de semaine, l’hiver en fin de semaine.

### 9.6 Texte promotionnel de saison

Modifiable en tout temps, sans revue (170 caractères) :
`promotions/texte-promotionnel/rentree/` (mi-août à fin septembre) et
`hiver/` (décembre à janvier). Hors saison, revenir à
`metadata/<langue>/promotional_text.txt`. Ne citez de prix nulle part.

### 9.8 Messages de rétention

Montrés dans l’App Store quand un abonné touche « Annuler l’abonnement »
(*Monétisation › Abonnements › Messages de rétention*, rôle Admin, App
Manager ou Marketing ; source : aide d’App Store Connect et annonce Apple du
4 novembre 2026). Aucun serveur n’est nécessaire : l’API Retention Messaging
(sur demande) sert seulement à choisir le message abonné par abonné.

- 10 messages au plus par app, un seul actif par abonnement ; un message peut
  couvrir plusieurs abonnements. En-tête (66 caractères au plus) et corps (144 au plus) obligatoires, dans chaque
  langue de la fiche (fr-CA, fr-FR, en-US) ; image facultative 3840 × 2160 ou
  5244 × 2950.
- **Aucun prix ni rabais dans le texte** (refus de la revue) : seulement ce que
  l’abonné garde ou perd, de façon exacte. Les rabais passent par les
  **offres de rétention**, jointes au message (10 au plus par abonnement) ; un
  abonné admissible voit l’offre à la place de l’image.
- Chaque message passe à la revue, à part de l’app. Une modification crée une
  nouvelle version ; l’ancienne reste en ligne jusqu’à l’approbation.

Textes et offres prêts : `promotions/retention/plus.txt` et `pro.txt`. Ce
qu’ils affirment est vérifié dans le code : sans abonnement, les devoirs déjà
saisis restent visibles et modifiables (seul l’ajout ouvre l’offre) ; la
consultation, iCloud et la planification jusqu’à 10 cours restent gratuites.

### 9.7 Calendrier annuel

| Mois | À faire |
| --- | --- |
| Janvier | Session d’hiver en cours (événement jusqu’au 2 févr.) ; code `HIVER2028` (Plus annuel) ; reconquête Pro jusqu’au 31, Plus du 2 au 31 ; texte promotionnel « hiver ». |
| Février | Retour au texte promotionnel normal ; bilan des échanges (*Ventes et tendances*, par nom de référence). |
| Mars – avril | Préparer la version de la rentrée ; joindre les écoles et associations pour l’automne. |
| Mai – juin | Créer les lots de codes `pro-enseignants` (expiration ≤ 6 mois) ; préparer les visuels des événements. |
| Juillet | Soumettre l’événement « Rentrée d’automne » ; programmer les offres de reconquête d’août ; créer le code `RENTREE2027`. |
| Août | 1er : promotion de l’événement et reconquête Pro ; 15 : début de l’événement, reconquête Plus, texte « rentrée », envoi des courriels aux associations et enseignants. |
| Septembre | Campagne en cours ; fin des codes et des offres le 30. |
| Octobre | Retour au texte normal ; bilan. |
| Novembre | Soumettre l’événement « Session d’hiver » ; programmer la reconquête de décembre ; créer `HIVER2028`. |
| Décembre | 1er : reconquête Pro ; 20 : promotion de l’événement ; texte « hiver ». |


## 10. Informations pour la revue (*Version › Informations pour la revue de l’app*)

| Champ | Valeur |
| --- | --- |
| Connexion requise | **Non** (aucun compte) |
| Contact | Jérémy Pichette, jj.p1114@icloud.com ; téléphone au format international `+1 …`, fourni par le secret GitHub `REVIEW_CONTACT_PHONE` (jamais écrit dans ce dépôt public) |
| Pièce jointe | Facultatif : un `donnees.json` d’exemple n’est pas nécessaire, l’app fournit des données d’exemple |

Notes (≤ 4 000 octets) : `metadata/review_notes.txt`, envoyé par le script, **en anglais** (l’équipe de revue lit l’anglais ; les libellés français de l’interface sont donnés entre parenthèses). Copie :

```
OptiHoraire requires no account and no sign-in.

The app is available in English and French; it follows the device language.
Labels below are given in English, with the French label in parentheses.

Quick test:
1. On first launch, choose "Both" ("Les deux"), then Continue ("Continuer").
2. "Generated Schedule" tab ("Horaire généré") › More menu (⋯) › "Load Sample Data"
   ("Charger les données d’exemple").
3. Tap "Generate" ("Générer"; ⌘G on Mac), then "Generate" in the sheet: the schedule appears.
4. "Agenda" tab ("Emploi du temps") › Import ("Importer") › "Generated Schedule" to add it
   to the agenda. "From Calendar…" ("Depuis Calendrier…") asks for calendar access
   (read-only); nothing is written. Both imports are part of OptiHoraire Plus: without a
   subscription, the offer appears.

Apple TV and Apple Watch show the data synced through iCloud (same account); on Apple TV,
the Generate tab also works once the data has been loaded on another device.
Siri: ask for your next class in OptiHoraire (in French: "Prochain cours dans OptiHoraire").

Free: viewing, iCloud, class reminders, basic agenda (manual entry, one .ics calendar,
overlaps), planning with up to 10 courses. The sample data (8 courses) stays under this limit.
OptiHoraire Plus: device calendars, several imported calendars, adding the generated
schedule, assignments and exams (with reminders and the Due widget), the Live Activity on
iPhone, planning with up to 40 courses.
OptiHoraire Pro: everything in Plus, unlimited planning and schedule scenarios
(compare scenarios, lock sessions).
Monthly or yearly, 14-day free trial.
Subscription screen: "Settings" tab ("Réglages") › "Subscription" section ("Abonnement") ›
"Explore Plus and Pro" ("Découvrir Plus et Pro") (Mac: OptiHoraire › Settings…, ⌘,).
It also opens from any locked feature, for example when adding an 11th course.
"Restore Purchases" ("Restaurer les achats") and "Redeem Code" ("Utiliser un code") are in
the same section. Testable with a sandbox account.

No data is collected: no server, no analytics; sync uses the user's own iCloud key-value
storage. Reminders are local notifications scheduled on the device.

Contact: Jérémy Pichette, jj.p1114@icloud.com
```

---

## Remplir App Store Connect automatiquement

Flux GitHub *Actions › Fiche App Store › Run workflow* : choisir **fiche**,
**abonnements** ou **tout** ; la case « appliquer » est décochée par défaut
(dry-run : le journal montre ce qui changerait, rien n’est écrit). Secrets du
dépôt : `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` (clé d’API, rôle
Admin ou App Manager) et, facultatif, `REVIEW_CONTACT_PHONE` (téléphone du
contact de revue, `+1 …` ; absent : celui d’App Store Connect est gardé). Les
deux scripts sont idempotents, ne créent pas de version et ne soumettent
**jamais** rien à la revue. Lancez d’abord en dry-run, puis avec « appliquer ».

| Script | Ce qu’il écrit |
| --- | --- |
| `Tools/asc_metadata.py` | Localisations de l’app et des versions 1.0 (`IOS`, `MAC_OS`, `TV_OS`, `VISION_OS`), copyright ; catégories Éducation / Productivité ; classification par âge (section 3, seulement les questions que l’API expose) ; droits sur le contenu ; URL d’accessibilité (`metadata/accessibility_url.txt`) ; informations pour la revue (section 10) ; prix **gratuit** (base Canada) s’il n’y a pas de calendrier de prix ; disponibilité dans tous les pays si aucune n’est réglée. Vérifie aussi le build et les captures. |
| `Tools/asc_subscriptions.py` | Groupe « OptiHoraire » et ses noms localisés ; les quatre abonnements (nom de référence, durée, niveau, Partage familial pour Plus seulement, note de revue, nom et description fr-CA / fr-FR / en-US) ; disponibilité dans tous les pays ; prix (point canadien le plus proche, égalisation d’Apple ailleurs, **jamais** de modification d’un prix existant sans `--force-prices`) ; essai gratuit de 2 semaines partout. |

À la fin, chaque script affiche **« À faire dans App Store Connect »** :
ce que l’API publique ne couvre pas (Confidentialité de l’app, accord des
apps payantes, statut de commerçant, captures, build, captures de revue des
abonnements, codes d’offre et offres de reconquête, lien des abonnements à la
version, envoi à la revue), avec le chemin dans l’interface.

En local :

```sh
pip install PyJWT cryptography requests
python3 Tools/asc_metadata.py --check ; python3 Tools/asc_subscriptions.py --check   # sans réseau
export ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_PRIVATE_KEY="$(cat AuthKey_XXXX.p8)"
python3 Tools/asc_metadata.py            # dry-run
python3 Tools/asc_subscriptions.py --apply
```

## Pages Web (`docs/`)

Français : `index.html` (présentation, aide, contact), `confidentialite.html`,
`accessibilite.html`. Anglais : `en/index.html` (Support), `privacy.html`
(gardée à la racine : c’est l’adresse déjà donnée à Apple et dans la
description), `en/accessibility.html`. Communs : `style.css`, `.nojekyll`.
Chaque page porte `lang`, des `<link rel="alternate" hreflang>` vers sa
version dans l’autre langue et un sélecteur de langue (Français / English).
Statiques, sans JavaScript ni police externe. Publiées par GitHub Pages
(*Settings › Pages › Deploy from a branch › main › /docs*) à
`https://jeremy-pichette.github.io/OptiHoraire-iOS/` (anglais :
`…/OptiHoraire-iOS/en/`) ; ce sont les adresses des fichiers `*_url.txt`, de
la description et de `Legal.privacyURL` dans l’app.
Contact public : jj.p1114@icloud.com. Vérifiez que les pages répondent en
HTTPS avant l’envoi à la revue.
