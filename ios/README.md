# Diario Salute — app iOS

Guscio nativo intorno alla web app. Aggiunge Apple Health (HealthKit).

**Guida passo passo per il tuo PC: [GUIDA.md](GUIDA.md).**

## Cosa c'è
- `Sources/DiarioSalute/App.swift`: app SwiftUI con WKWebView e ponte JavaScript.
- `Sources/DiarioSalute/HealthKitManager.swift`: legge i dati di Salute e li pubblica.
- `Sources/DiarioSalute/NotificationManager.swift`: notifiche locali (permesso, programmazione, ponte `window.webkit.messageHandlers.notify`).
- `Info.plist` + `App.entitlements`: testo del permesso e entitlement HealthKit.
- `xtool.yml` + `Package.swift`: build sul tuo PC con xtool.
- `project.yml`: progetto Xcode generato da XcodeGen, usato in CI.
- `../.github/workflows/ios.yml`: build e caricamento su TestFlight da GitHub.

## 1. Provarla sul tuo iPhone (Windows, senza Mac)

1. Installa WSL 2 con Ubuntu: PowerShell come amministratore, `wsl --install`, riavvia.
2. Dentro Ubuntu installa Swift, `usbmuxd` e `usbipd-win` su Windows (serve per passare la porta USB).
3. Installa xtool: segui `https://xtool.sh/documentation/xtool/installation-linux`.
4. Prepara l'SDK Darwin: `xtool setup` e `xtool sdk`.
5. Accedi con il tuo Apple ID: `xtool auth`.
   - Con l'account a pagamento scegli **API Key**. Usa l'API pubblica di App Store Connect.
   - Con l'account gratis scegli **Password**. xtool usa API private di Apple per il login.
     In questo caso usa un Apple ID separato, non il tuo personale.
6. Collega l'iPhone con il cavo e sbloccalo.
7. Da questa cartella: `xtool dev`.
8. Sul telefono: accetta il profilo dello sviluppatore in Impostazioni › Generali › VPN e gestione dispositivi.
9. Apri l'app e concedi l'accesso a Salute.

Con l'Apple ID gratis l'app scade dopo 7 giorni. Con l'account a pagamento dura un anno.

## 2. Pubblicarla sull'App Store

Serve l'Apple Developer Program (99 $/anno). Questi passaggi li puoi fare solo tu, perché servono il tuo account e le tue chiavi.

1. **App ID.** In Certificates, Identifiers & Profiles crea un App ID `com.cristian.diariosalute` e attiva la capability **HealthKit**.
2. **App Store Connect.** Crea una nuova app: nome "Diario Salute", bundle ID uguale, categoria Salute e fitness.
3. **Chiave API.** In App Store Connect › Utenti e accesso › Integrazioni crea una chiave. Scarica il file `.p8`. Segna Key ID e Issuer ID.
4. **Secret su GitHub.** Nel repository, Settings › Secrets and variables › Actions, aggiungi:
   - `APPLE_TEAM_ID`: il Team ID (10 caratteri).
   - `ASC_KEY_ID`: il Key ID della chiave.
   - `ASC_ISSUER_ID`: l'Issuer ID.
   - `ASC_KEY_P8`: il contenuto del file `.p8`.
5. **Build.** Metti un tag `ios-v1.0` e fai push. Oppure lancia il workflow "iOS TestFlight" a mano.
6. **TestFlight.** Quando la build è pronta, installala dal TestFlight e prova Salute.
7. **Revisione.** Compila la scheda: screenshot, descrizione, privacy policy, età. Spiega nella nota per la revisione come usi HealthKit.

## 3. Cosa legge HealthKit

Passi, calorie attive, minuti di esercizio, frequenza cardiaca, frequenza a riposo, HRV, peso, sonno (totale, profondo, REM, tempo a letto), lo storico delle misurazioni corporee degli ultimi 2 anni (dal campo `body`: peso, massa grassa in %, massa grassa in kg, massa magra, BMI) e lo storico giornaliero degli ultimi 12 mesi di passi (`stepsDaily`) e sonno (`sleepDaily`), usato dai grafici in Progressi.

I dati arrivano alla pagina come oggetto JavaScript:

```js
window.diarioHealth
// { steps: 8420, hrv: 62, sleep: { asleepHours: 7.2, deepHours: 1.3, ... },
//   body: [{ date: "2026-12-15", weight: 76.2, bodyFat: 17.1, fatMass: 13.03, leanMass: 58.3, bmi: 24.7 }],
//   stepsDaily: [{ date: "2026-12-15", steps: 8420 }],
//   sleepDaily: [{ date: "2026-12-15", asleepHours: 7.2, deepHours: 1.3, remHours: 1.6, inBedHours: 8.1 }], ... }
```

La pagina riceve anche un evento:

```js
window.addEventListener('diariohealth', (e) => {
  console.log(e.detail);
});
```

Per chiedere un aggiornamento: `window.DiarioHealth.refresh()`.

## 3b. Notifiche (locali, senza server)

Dentro l'app la pagina non usa ntfy ne' il server TrueNAS. Se trova il ponte nativo (`window.webkit.messageHandlers.notify`), manda a Swift i promemoria dei prossimi 14 giorni e Swift li programma con `UNUserNotificationCenter`. Funzionano anche con l'app chiusa.

Comandi dal ponte:

```js
window.webkit.messageHandlers.notify.postMessage({ id: "1", action: "request" });                              // permesso
window.webkit.messageHandlers.notify.postMessage({ id: "2", action: "sync", items: [{ id, at, title, body, url }] }); // promemoria (at in secondi Unix)
window.webkit.messageHandlers.notify.postMessage({ id: "3", action: "test", title: "Diario Salute", body: "...", delay: 10 }); // prova
```

Swift risponde chiamando `window.__diarioNotifyReply(id, json)`. Al tocco di una notifica con `url`, la pagina riceve l'evento `diarionotifyopen`.

Sul sito normale (browser) resta tutto come prima: ntfy o server personale.

## 4. Cosa non ho potuto provare

- Il codice Swift (HealthKit e notifiche locali) non è compilato: qui non ho Swift, Xcode né un iPhone. Le notifiche vanno provate sul telefono con il pulsante "Prova ad app chiusa".
- La firma e il caricamento su App Store Connect non sono stati eseguiti: servono il tuo account e le tue chiavi.
- La web app legge `window.diarioHealth.body` (Progressi › Andamento corporeo), `stepsDaily` (grafico Passi giornalieri) e `sleepDaily` (grafico Qualità & Debito sonno). I grafici si riempiono in automatico da Apple Health; nella Home non ci sono piu' inserimento manuale di passi, sonno, bilancia o "Come ti senti". Per il corpo il primo import puo' sostituire valori gia' presenti in quei giorni; dopo, i valori modificati a mano non vengono sovrascritti.

## 5. Avvertenze

- L'app carica il sito online `https://health-diary-4004a.web.app`. Se il sito non è pubblicato, l'app mostra una pagina bianca.
- Per l'App Store un'app che è solo un sito dentro un guscio può essere rifiutata (linea guida 4.2). HealthKit aiuta, ma conviene aggiungere funzioni native: notifiche, widget, riepilogo salute.
- HealthKit richiede un motivo chiaro e dati veri. Non inventare dati.
