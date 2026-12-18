# Med Cast pour Windows, macOS et Android TV

Ouvrir **Med Cast TV** sur le téléviseur, puis **Med Cast** sur le PC ou le Mac. Les deux appareils doivent être sur le même réseau IPv4 privé. Le récepteur reste une application indépendante de Med TV. Aucun service permanent, aucune modification du lanceur, aucun GMS, serveur distant ou envoi de télémétrie.

## Windows 10 version 2004 ou supérieure et Windows 11, x64

Lancer MedCast.exe dans le paquet Windows autonome. Pour récupérer la dernière compilation, ouvrir [Actions](https://github.com/medbjaoui/MedCast/actions/workflows/windows.yml), choisir une exécution verte et télécharger MedCast-Windows-x64 avec un compte GitHub. Le fichier local ou compilé par Actions est non signé. Une édition Windows N nécessite les composants multimédias de Windows.

Avec le SDK .NET 8, depuis la racine du projet, exécuter dans PowerShell

```powershell
dotnet build windows-sender/MedCast.sln
dotnet publish windows-sender/MedCast.csproj -c Release -r win-x64 --self-contained true -o build/windows
.\build\windows\MedCast.exe
```

Choisir la TV ou saisir son IP, cliquer sur **Choisir un écran ou une fenêtre**, sélectionner la qualité et la sortie audio puis **Partager**. Le sélecteur est celui de Windows.Graphics.Capture. Le PC utilise D3D11, la conversion NV12 et Media Foundation pour H.264, avec repli logiciel. WASAPI via NAudio et Media Foundation assurent la capture et l’encodage AAC. Réduire la fenêtre laisse l’icône dans la zone de notification.

Le protocole C# a été testé avec Java. La capture Windows, le son et les pilotes d’encodage restent à valider sur un PC physique. Les mesures TV plus bas proviennent du Mac.

## Une seule sortie audio

- **PC uniquement** ou **Mac uniquement** par défaut. Le son reste local et aucun paquet audio ne part vers la TV.
- **TV uniquement** coupe temporairement la sortie par défaut de l’ordinateur et transmet le son capturé. Le mode muet antérieur est conservé et le niveau de volume reste inchangé. Éviter de changer de périphérique ou de réactiver le son local pendant la diffusion. Arrêter avant de changer de mode.
- Selon le pilote, une sortie muette peut aussi couper la capture en boucle locale. Vérifier avec une vidéo courte. Si l’application est tuée brutalement et que le son local reste coupé, réactiver cette sortie manuellement. Le réglage concerne la sortie système par défaut, pas les applications routées vers un autre périphérique.

## Utilisation sur Mac

1. Sur macOS 14 ou ultérieur, **Choisir avec macOS…** ouvre le sélecteur système pour autoriser une fenêtre ou un écran à la demande. Pour obtenir la liste complète, autoriser Med Cast à accéder au réseau local et à enregistrer l’écran et le son système dans les réglages de confidentialité de macOS. Relancer l’application si demandé. Choisir **Actualiser** après avoir ouvert une nouvelle fenêtre.
2. Choisir l’écran ou la fenêtre, puis le son et la qualité. Économie envoie du 720p30 à 2 Mbit/s, Normal du 720p30 à 4 Mbit/s et Fluide du 720p60 à 6 Mbit/s. Ce sont des cibles. Un bureau fixe peut produire très peu d’images. Commencer en Normal.
3. Choisir la TV dans le menu pour démarrer directement, ou saisir l’IP affichée par la TV et cliquer sur **Partager**. Saisir le PIN à quatre chiffres dans la minute. Le programme de test et l’application graphique ont des identités distinctes. Chacun demande son propre jumelage.
4. **OK** sur la télécommande affiche les mesures. **Retour** quitte le récepteur. Sur l’écran d’attente, **Menu** efface tous les jumelages. Sur le Mac, utiliser **Arrêter** dans la fenêtre ou la barre des menus. Pour changer la source ou le son, arrêter puis relancer le partage.

Utiliser uniquement un réseau personnel de confiance. Le jumelage authentifie les appareils avec des clés éphémères P-256, HMAC-SHA256 et un secret mémorisé dans les préférences locales. Le PIN est court et le flux multimédia TCP circule en clair. Ne pas exposer les ports sur Internet. Fermer le récepteur quand il ne sert pas. Un contenu protégé par DRM peut rester noir.

## Compiler sur Mac

Xcode ou ses outils en ligne de commande avec Swift et un SDK macOS récent. La cible est macOS 13 ou ultérieur. Le binaire est compilé pour l’architecture du Mac courant. La signature ad hoc convient au test local. Pour une diffusion publique, prévoir une signature Developer ID et la notarisation.

```sh
./mac-sender/build.sh
open "mac-sender/build/Med Cast.app"
```

L’application installée sur la machine de développement est dans ~/Applications/Med Cast.app. Une recompilation peut nécessiter de renouveler les autorisations macOS.

## Compiler et installer la TV

JDK 17, SDK Android plateforme 34, Build Tools 34.0.0, Platform Tools, bash, zip et openssl. Le wrapper Gradle 8.12 exécute build.sh qui utilise javac, aapt2, d8, zipalign et apksigner. Aucun dépôt de bibliothèques Android requis. Le wrapper télécharge Gradle au premier lancement si nécessaire. Avec un JDK 25, sélectionner le JDK 17 avant le lancement.

```sh
cd android-receiver
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
export PATH="$JAVA_HOME/bin:$PATH"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
# Une seule fois, uniquement si aucune clé n’existe
test -f "$HOME/.medcast/tv.jks" || ./key.sh
./gradlew assembleRelease
TV=192.168.0.100:5555
adb connect "$TV"
adb -s "$TV" install --no-incremental -r build/MedCastTV.apk
adb -s "$TV" shell am start -n fr.medcast/.TV
```

Remplacer l’adresse si elle change. Sauvegarder en lieu sûr les deux fichiers ~/.medcast/tv.jks et ~/.medcast/pass. Ils sont privés et exclus de la livraison. La même clé est nécessaire pour les mises à jour. Ne jamais désactiver com.cvte.tv.launcher.saturn ni modifier une application système.

## Transport et ressources

- UDP 47770 pour la découverte par diffusion, TCP 47771 pour le contrôle et les médias. TCP_NODELAY conserve l’ordre et simplifie la récupération des pertes sur cette TV peu dotée en RAM. Une retransmission peut bloquer les deux pistes et dépasser 150 ms.
- En-tête réseau big-endian de 13 octets. Type sur un octet (0 texte UTF-8, 1 H.264 Annex B, 2 AAC-LC brut), PTS en microsecondes sur huit octets, taille sur quatre octets, puis au plus 512 Kio. Les commandes 720 et 540 initialisent les décodeurs, PING demande les statistiques et END ferme la session.
- ScreenCaptureKit fournit des surfaces NV12 à VideoToolbox, sans lecture CPU des pixels dans l’émetteur. Accélération matérielle demandée avec repli autorisé, profil Main, sans réordonnancement, image clé toutes les secondes. AVAudioConverter produit de l’AAC stéréo 48 kHz à 128 kbit/s.
- MediaCodec matériel vers SurfaceView. Trois images au plus sont en attente dans la logique vidéo de l’application. Les buffers internes du pilote restent sous le contrôle du système. Horloge commune pour les PTS, marge initiale de 40 ms, correction du son via AudioTrack et abandon des images trop tardives. Le mode Wi-Fi faible latence est demandé uniquement pendant le partage.
- Deux intervalles dégradés consécutifs (RTT supérieur à 120 ms, plus d’une perte ou retard supérieur à 45 ms) réduisent le débit aux deux tiers jusqu’à 1,5 Mbit/s puis à 960 × 540 à 1,2 Mbit/s. Redémarrer pour retrouver le profil initial. Les pertes comptent les images vidéo abandonnées au rendu. Le RTT mesure un échange sur le flux TCP, pas le délai entre l’écran et la dalle.

## Tests reproductibles depuis la racine

```sh
./tests/run.sh
./tests/device.sh 192.168.0.100
./tests/device.sh 192.168.0.100 --window
./tests/device.sh 192.168.0.100 --window --drop
```

Le premier script teste Swift et Java, le PIN avec zéro initial, les trames, la baisse de qualité et un faux récepteur sur 127.0.0.1. Il décode 35 images avec VideoToolbox et vérifie les paquets AAC. Les tests TV utilisent respectivement une mire avec bips légers, une fenêtre chronomètre isolée (macOS 14.4+) et un passage forcé à 540p suivi d’une coupure. Le PIN se saisit dans le terminal. Les scripts ne partagent pas le bureau.

### Test de compatibilité C# et Java

Depuis la racine, avec .NET 8 et un JDK, exécuter

```sh
mkdir -p build
javac -d build android-receiver/src/main/java/fr/medcast/Pair.java android-receiver/src/main/java/fr/medcast/Wire.java tests/Peer.java
dotnet run --project tests/Protocol
```

Le récepteur Java temporaire écoute uniquement sur 127.0.0.1. Il contrôle la preuve du PIN, la reconnexion mémorisée et une trame binaire émise par le client C#.

### Résultats sur le matériel cible avec macOS

- APK vérifié avec signatures v2 et v3. TV SMART_TV Amlogic, API 34, 1280 × 720. Découverte UDP, jumelage et reconnexion validés. Le journal montre c2.amlogic.avc.decoder et c2.android.aac.decoder.
- 35/35 images décodées en boucle locale, 14 paquets AAC pour 300 ms. Fenêtre ScreenCaptureKit visible sur la TV. Passage 720p vers 540p et retour à l’attente après coupure vérifiés.
- Mesures ponctuelles de 22 à 27 Mio PSS, environ 30 i/s en régime stable. RTT souvent de 8 à 21 ms avec des pics jusqu’à 907 ms selon l’essai. La cible de 150 ms de bout en bout reste à vérifier. Les tests courts ne garantissent pas la stabilité sur plusieurs heures.

### Vérifications manuelles complémentaires

- [ ] Sous Windows, tester écran et fenêtre sur Intel, AMD ou NVIDIA, puis vérifier le repli logiciel.
- [ ] Tester les deux sorties audio séparément et vérifier le retour du son à l’arrêt et à la déconnexion, y compris si le périphérique était muet avant le partage.

- [ ] Depuis Med TV, vérifier la bannière et l’ouverture à la télécommande. Tester OK, Retour et la relance.
- [ ] Essayer un PIN erroné puis un PIN valide dans l’application graphique. Reconnecter sans PIN.
- [ ] Tester écran entier, fenêtre non 16:9, curseur, arrêt par le menu et fermeture de la source.
- [ ] Lire une vidéo locale avec claquements visibles et audibles. Contrôler le décalage labial après 20 minutes, puis vérifier la coupure du son.
- [ ] Comparer les trois profils, avec et sans trafic Wi-Fi concurrent. Filmer le Mac et la TV ensemble à haute fréquence avec un chronomètre pour mesurer le délai réel.
- [ ] Répéter les coupures et surveiller la mémoire avec adb shell dumpsys meminfo fr.medcast. Vérifier aussi la stabilité à 60 i/s.

## Dépannage

TV absente de la liste — saisir l’IP privée à la main, vérifier le réseau invité, l’isolation Wi-Fi et les autorisations du réseau local. Le récepteur doit rester au premier plan.

Écran noir ou source absente — vérifier l’autorisation macOS, ouvrir une fenêtre visible et actualiser. Tester le chronomètre pour isoler un problème de droits ou de contenu protégé.

Saccades — privilégier Économie, rapprocher les appareils du point d’accès et éviter les transferts concurrents. Le débit Internet de la box ne mesure pas le débit entre les deux appareils. Pour diagnostiquer le récepteur, utiliser adb logcat -s MedCast:W. Une EOFException lors d’une coupure volontaire est attendue.
