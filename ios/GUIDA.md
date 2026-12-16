# Guida: dal PC Windows all'iPhone

Questa guida porta l'app sul tuo iPhone, con Apple Health, senza Mac e senza App Store.
Segui i passi in ordine. I comandi si copiano e si incollano.

Tempo: circa 1 ora la prima volta. Serve una connessione veloce: scarichi Xcode (circa 2 GB).

---

## Dove sono i file (leggi prima)

- **Cartella del progetto in Ubuntu**: `~/healthdiary`, cioè `/home/crifr/healthdiary`. Qui fai `git pull`.
- **Cartella dell'app iPhone**: `~/healthdiary/ios`, cioè `/home/crifr/healthdiary/ios`. Qui lanci `xtool dev`.
- **`public/index.html`**: la pagina che vedi (grafica, grafici, calcoli, AI). È scritta in **HTML, CSS e JavaScript**. È la stessa pagina sia sul sito `https://health-diary-4004a.web.app` sia dentro l'app iPhone.
- **`ios/`**: l'app iPhone vera e propria. È scritta in **Swift** (SwiftUI, WebKit, HealthKit, notifiche). È quella che xtool compila e installa.
- **GitHub**: repository `crifrizzarin/healthdiary`. Le mie modifiche vanno sul ramo `freebuff/37f83d6106e5781f23c37d07` (quello che xtool usa con `git clone -b`). Firebase pubblica il sito quando arriva un push sul ramo `main`: finché le modifiche restano sul mio ramo, il sito online non cambia.

---

## Fase 0 — Cosa serve

- Windows 10 (2004 o più nuovo) o Windows 11, 64 bit.
- Virtualizzazione attiva nel BIOS (di solito è già attiva).
- Almeno 25 GB liberi.
- iPhone con iOS 17 o più nuovo e il cavo.
- Un Apple ID nuovo e gratuito, da usare solo per questo. Non il tuo personale.

**Copiare e incollare nei terminali**

- **PowerShell / CMD (finestra classica)**: tasto destro del mouse = incolla. Ctrl+V non funziona. Ctrl+C ferma il comando, non copia.
- **Ubuntu**: seleziona con il mouse, Ctrl+Shift+C per copiare, Ctrl+Shift+V per incollare. Anche il tasto destro funziona.
- **Windows Terminal** (se lo hai): Ctrl+Shift+C e Ctrl+Shift+V in tutte le schede.
- Per attivare Ctrl+V anche nel PowerShell classico: tasto destro sulla barra del titolo › Proprietà › Opzioni › spunta "Modalità di modifica rapida" e "Usa CTRL+MAIUSC+C/V come copia/incolla".

---

## Fase 1 — Installa WSL e Ubuntu

Apri **PowerShell come amministratore** e scrivi:

```
wsl --install -d Ubuntu-24.04
```

Al primo avvio Ubuntu chiede un nome utente e una password (sono per Linux, non per Apple). Annotali. Poi la finestra diventa Ubuntu: il prompt diventa verde, tipo `crifr@Cristian:~$`. Puoi anche non riavviare: se Ubuntu parte, va bene.

**Come capire dove sei**

- `PS C:\...>` = Windows (PowerShell). Qui funzionano `wsl` e `winget`.
- `crifr@Cristian:~$` = Ubuntu. Qui funzionano `sudo` e `apt`. Il comando `wsl` qui non esiste: dà "command not found".

Se sei in Ubuntu e vuoi tornare a PowerShell, apri una nuova finestra **PowerShell come amministratore** dal menu Start. Per Ubuntu, apri **Ubuntu 24.04** dal menu Start. Puoi tenerle aperte tutte e due.

Controllo facoltativo, in PowerShell:

```
wsl --status
```

Deve dire versione 2.

---

## Fase 2 — Collega la porta USB

Serve perché WSL non vede l'USB da solo.

In PowerShell come amministratore:

```
winget install usbipd
```

Chiudi e riapri PowerShell come amministratore (importante: la finestra vecchia non trova `usbipd`). Collega l'iPhone. Poi:

```
usbipd list
```

Cerca la riga con **Apple** e il tuo iPhone. Prendi il BUSID, per esempio `4-4`. Poi:

```
usbipd bind --busid 4-4
usbipd attach --wsl --busid 4-4
```

`bind` si fa una volta. `attach` si rifà ogni volta che ricolleghi il telefono.

**Importante**: tieni una finestra di Ubuntu aperta. Se Ubuntu è chiuso, `attach` dà l'errore "There is no WSL 2 distribution running". Aprilo e rifai `attach`.

---

## Fase 3 — Installa Swift e xtool dentro Ubuntu

Apri **Ubuntu** dal menu Start. Poi incolla questi comandi, uno blocco alla volta.

Dipendenze:

```
sudo apt update
sudo apt install -y binutils git gnupg2 libc6-dev libcurl4-openssl-dev libedit2 \
  libgcc-13-dev libpython3-dev libsqlite3-0 libstdc++-13-dev libxml2-dev \
  libncurses-dev libz3-dev pkg-config tzdata unzip zlib1g-dev libfuse2t64 \
  usbmuxd libimobiledevice-utils
```

Swift 6.4.3 (circa 1,1 GB):

```
cd /tmp
curl -LO https://download.swift.org/swift-6.4.3-release/ubuntu2404/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE-ubuntu24.04.tar.gz
tar xzf swift-6.4.3-RELEASE-ubuntu24.04.tar.gz
sudo rm -rf /opt/swift
sudo mv swift-6.4.3-RELEASE-ubuntu24.04 /opt/swift
grep -q '/opt/swift/usr/bin' ~/.bashrc || echo 'export PATH=/opt/swift/usr/bin:$PATH' >> ~/.bashrc
source ~/.bashrc
swift --version
```

Deve rispondere `Swift version 6.4.3`. Se il download dà errore, controlla la versione più nuova su swift.org/install/linux.

xtool:

```
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o xtool
chmod +x xtool
sudo mv xtool /usr/local/bin/
xtool --help
```

Avvia il servizio che parla con l'iPhone (in WSL non parte da solo):

```
sudo usbmuxd
```

Se dice che è già in esecuzione, va bene. Tieni il telefono **sbloccato** e tocca **Fidati** se compare la richiesta. Poi controlla:

```
ideviceinfo | head
```

Se vedi il nome del telefono, va bene.

---

## Fase 4 — Scarica Xcode

Sul **browser di Windows** apri:

```
https://developer.apple.com/download/all/?q=Xcode
```

Accedi con l'Apple ID nuovo. Accetta la licenza. Scarica **Xcode 27.1** (file `.xip`).
Annota dove lo salvi, di solito `C:\Users\TUONOME\Downloads\Xcode_27.1.xip`.

In WSL quel file si trova qui:

```
/mnt/c/Users/TUONOME/Downloads/Xcode_27.1.xip
```

Sostituisci `TUONOME` con il tuo nome utente di Windows.

---

## Fase 5 — Prepara l'iPhone

Sul telefono:

1. Impostazioni › Privacy e sicurezza › **Modalità sviluppatore** › attiva. Il telefono si riavvia.
2. Collega il cavo e tocca **Fidati**.

---

## Fase 6 — Compila e installa

Nella finestra Ubuntu, scarica il progetto da GitHub (il repository è pubblico, non serve login):

```
git clone -b freebuff/37f83d6106e5781f23c37d07 https://github.com/crifrizzarin/healthdiary.git ~/healthdiary
cd ~/healthdiary/ios
```

Il progetto finisce in `~/healthdiary` (cioè `/home/crifr/healthdiary`). I comandi `git` si fanno in `~/healthdiary`; `xtool` si usa in `~/healthdiary/ios`.

Se un giorno modifico il codice, in Ubuntu basta:

```
cd ~/healthdiary
git pull
cd ~/healthdiary/ios
xtool dev
```

Login Apple:

```
xtool auth
```

Scegli **1: Password**. Inserisci email e password dell'Apple ID nuovo. Se chiede il codice a due fattori, scrivilo.

SDK:

```
xtool setup
```

Alla domanda sul file Xcode, incolla:

```
/mnt/c/Users/crifr/Downloads/Xcode_27.1.xip
```

Attendi. Estrae l'SDK. Può durare 10-20 minuti.

Compila e installa:

```
xtool dev
```

Alla fine l'app appare sull'iPhone. La prima volta il telefono chiede di fidarsi dello sviluppatore:
Impostazioni › Generali › VPN e gestione dispositivi › fidati.

---

## Fase 7 — Verifica Apple Health

1. Apri l'app.
2. All'avvio chiede il permesso per Salute. Tocca **Consenti** e attiva le voci.
3. In alto compare una pillola: `Salute · 8420 passi · 62 ms HRV`.

Se la pillola compare, HealthKit funziona. Se non compare, il permesso è negato: Impostazioni › Salute › Accesso e dispositivi › Diario Salute.

---

## Fase 8 — Notifiche dell'app

Dentro l'app le notifiche sono locali: le programma l'iPhone, senza ntfy e senza server TrueNAS.

1. Nell'app: **Profilo** › sezione Notifiche.
2. Tocca **Attiva**. L'iPhone chiede il permesso: tocca **Consenti**.
3. Attiva **Notifiche con l'app chiusa**.
4. Tocca **Prova ad app chiusa**, chiudi l'app e aspetta 10 secondi. La notifica deve arrivare.

Cosa arriva: promemoria delle routine, promemoria giornaliero e consiglio della sera. L'app li riprogramma ogni volta che la apri, per i prossimi 14 giorni e al massimo 60 avvisi (iOS tiene al massimo 64 notifiche in attesa). Se non apri l'app per più di 14 giorni (o prima, se hai molte routine), i promemoria si fermano finché non la riapri.

Limite: se hai attivato il consiglio AI della sera, la notifica arriva all'orario scelto, ma il testo completo lo leggi aprendo l'app.

Il sito nel browser continua a usare ntfy o il server come prima. Il blocco nuovo compare solo dentro l'app iPhone.

---

## Ogni 7 giorni

Con l'Apple ID gratis la firma scade. L'app non si apre più. Non perdere i dati: sono nel tuo account.

Ricollega il telefono. In PowerShell (amministratore): `usbipd attach --wsl --busid 3-1`. Poi in Ubuntu:

```
cd ~/healthdiary
git pull
cd ~/healthdiary/ios
xtool dev
```

---

## Problemi comuni

**`AFCClient.Error.muxError`**
Il telefono non è passato a WSL. Rifai `usbipd attach`. Se non basta, apri iTunes su Windows e lascialo aperto: xtool passa da lì.

**`ideviceinfo: ERROR: No device found!`**
1. Sblocca l'iPhone e lascialo acceso. Tocca **Fidati** se compare.
2. In PowerShell: `usbipd list`. Per la riga 3-1 deve esserci scritto **Attached** (o Shared). Se no, rifai `usbipd attach --wsl --busid 3-1` con Ubuntu aperto.
3. In Ubuntu: `sudo usbmuxd`. Poi riprova `ideviceinfo | head`.

**L'app è bianca**
Il sito `https://health-diary-4004a.web.app` non è online. Pubblicalo su Firebase, oppure copia il sito dentro l'app (vedi README).

**"Untrusted Developer"**
Impostazioni › Generali › VPN e gestione dispositivi › fidati dello sviluppatore.

**Salute non chiede il permesso**
L'entitlement non è stato applicato. Controlla `App.entitlements` e `xtool.yml`. Con l'account gratis può non funzionare: in quel caso servono i 99 $/anno oppure i Comandi Rapidi.

**Le notifiche dell'app non arrivano**
1. Controlla il permesso: Impostazioni › Diario Salute › Notifiche › Consenti notifiche.
2. Nell'app: Profilo › Notifiche con l'app chiusa attivo, poi riapri l'app per riprogrammare gli avvisi.
3. Se hai rifatto la firma dopo 7 giorni, riapri l'app almeno una volta.

**Il sito online non cambia dopo un push**
Firebase pubblica solo il ramo `main`. Se le modifiche sono sul ramo `freebuff/37f83d6106e5781f23c37d07`, il sito resta com'è finché non le unisci a `main`.
