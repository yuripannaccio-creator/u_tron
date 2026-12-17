# U_tron per iPhone e iPad — prova tecnica

Progetto iOS nativo SwiftUI, personale e non pubblicato, creato per verificare due cose:

1. l'accesso **Sign in with ChatGPT** usando il piano ChatGPT Plus di Yuri in un'app locale/open-source;
2. una prima risposta reale tramite **Responses API in streaming**, senza API key e senza costi oltre l'abbonamento Plus già attivo.

L'interfaccia riprende il riferimento di Yuri: fondo nero, accenti rossi, header `U_TRON / PERSONAL INTELLIGENCE SYSTEM`, selettore **U_tron / ChatGPT / Insieme**, campo chat e nucleo centrale sempre in movimento anche senza interazioni. Gli stati sono `IN ATTESA`, `IN ASCOLTO`, `ELABORAZIONE` e `RISPOSTA`.

> Stato attuale: il codice è stato preparato e controllato staticamente, ma **non è ancora stato compilato con Xcode né provato su iPhone o iPad**. La compilazione va validata con GitHub Actions e il login sui dispositivi reali.

## Cosa è reale

- App SwiftUI nativa universale per iPhone e iPad, iOS 17+, bundle ID provvisorio `com.yuripannaccio.utron`.
- Nucleo animato con `TimelineView` e `Canvas`: onde, anelli in rotazione opposta, tacche, scansione, particelle, bagliore e pulsazione hanno ritmi indipendenti. Le interazioni cambiano solo velocità/intensità. Con “Riduci movimento” attivo, iOS congela correttamente l'animazione.
- Flusso OAuth OpenAI con PKCE S256, `state` e `nonce`:
  - autorizzazione su `https://auth.openai.com/api/accounts/authorize`;
  - prima registrazione con `client_id=dynamic_agent_client`, `agent_name_hint=U_tron` e `ext_agent_host_id` stabile nel formato `urn:uuid:...`, persistito nel Keychain;
  - scope `openid profile email offline_access resource.invoke chatgpt.tokens.use.direct`;
  - `resource=https://api.openai.com/v1`;
  - redirect loopback `http://127.0.0.1:1455/auth/callback` (se la porta è occupata, viene scelta una porta libera mantenendo lo stesso percorso e usando lo stesso `redirect_uri` in autorizzazione e scambio token);
  - scambio del codice su `https://auth.openai.com/api/accounts/oauth/token` con il `client_id` emesso nella callback, senza client secret;
  - verifica di `state` e della presenza dello scope `chatgpt.tokens.use.direct`;
  - refresh con grant `refresh_token`, `client_id` emesso e `resource`.
- Credenziali OAuth salvate solo nel **Keychain iOS** (`AfterFirstUnlockThisDeviceOnly`). Non sono in `UserDefaults`, log o repository.
- Catalogo modelli da `GET https://api.openai.com/v1/models` con access token Bearer. L'app sceglie un modello presente nel catalogo dell'account; `gpt-5-mini` è solo il fallback configurabile prima del caricamento.
- Inferenza su `POST https://api.openai.com/v1/responses` con `store=false` e `stream=true`; parsing SSE di `response.output_text.delta`, `response.completed` e `response.failed`.
- Modalità:
  - **U_tron**: istruzioni persona U_tron;
  - **ChatGPT**: nessuna istruzione persona aggiuntiva;
  - **Insieme**: per ora una sola richiesta con istruzioni combinate, non due chiamate separate.

## Cosa resta da validare

1. **Callback loopback su iPhone e iPad.** L'app avvia un `NWListener` solo su `127.0.0.1` prima di aprire `SFSafariViewController`, poi interpreta la richiesta HTTP `GET /auth/callback`, risponde con una pagina di successo e chiude la sheet. È la parte più incerta: va provata sul dispositivo reale.
2. **Idoneità dell'account e dell'app.** Il piano Plus deve risultare idoneo e OpenAI deve concedere lo scope `chatgpt.tokens.use.direct`. Se non lo concede, l'app si ferma con un errore esplicito e non passa a una chiave API a pagamento.
3. **Firma dell'ID token.** Sono implementati controlli ragionevoli sui claim `iss`, `aud`, `exp` e `nonce`, ma la verifica crittografica della firma tramite JWKS è ancora un TODO esplicito nel codice. Non va considerata completa.
4. **Compilazione.** Qui non è disponibile Xcode: la prima build reale avviene nel workflow GitHub Actions.
5. **Open-source e repository.** La licenza MIT è preparata e il repository previsto è quello pubblico `u_tron-ios`, ma il codice non è ancora stato caricato. Il percorso scelto è il repository pubblico, per allinearsi al percorso open-source/locale e alla compilazione gratuita su Mac cloud. Pubblicare il codice non significa pubblicare l'app né condividere conversazioni, token o dati personali, che non devono mai entrare nel repository.

## Struttura modulare

```text
UTron/
  App/          punto di ingresso SwiftUI
  Views/        ContentView, OrbView separata, SafariView
  Auth/         OAuth/PKCE, loopback, controlli ID token
  Networking/   catalogo modelli e Responses API SSE
  Storage/      Keychain
  Models/       modalità agente, stati, messaggi, credenziali
project.yml     definizione XcodeGen
.github/workflows/build-ipa.yml
```

Questa separazione permette di modificare interfaccia, nucleo, autenticazione, rete o memoria senza ricreare l'app da capo.

## Generare l'IPA senza Mac

Il workflow GitHub Actions è solo manuale (`workflow_dispatch`), così non consuma minuti a ogni modifica.

1. Crea il repository GitHub pubblico `u_tron-ios` e carica questa cartella: vedi la nota open-source sopra.
2. Apri la scheda **Actions** del repository.
3. Seleziona **Build unsigned IPA**.
4. Premi **Run workflow**.
5. A build riuscita, scarica l'artifact **U_tron-unsigned-ipa** e decomprimilo: contiene `U_tron-unsigned.ipa`.

Nel workflow, un runner macOS installa XcodeGen, genera `UTron.xcodeproj`, compila per `iphoneos` con firma disattivata, impacchetta `Payload/UTron.app` nell'IPA e carica l'artifact.

## Installare su iPhone e iPad da Windows con AltStore

1. Installa AltServer sul PC Windows seguendo la guida ufficiale AltStore e installa AltStore su iPhone e iPad.
2. Collega il dispositivo (iPhone o iPad) e il PC alla stessa rete Wi-Fi; per la prima configurazione potrebbe servire il cavo USB.
3. Trasferisci lo stesso `U_tron-unsigned.ipa` su ciascun dispositivo o rendilo raggiungibile da AltStore: è un'app universale, non servono due IPA diverse.
4. In AltStore apri **My Apps**, tocca **+** e seleziona l'IPA.
5. Firma con il tuo Apple ID gratuito e, se iOS lo chiede, autorizza il profilo sviluppatore nelle impostazioni.
6. Lascia AltServer in esecuzione sul PC, idealmente con avvio automatico, e attiva l'aggiornamento in background di AltStore.

Con Apple ID gratuito la firma dura **7 giorni**. AltStore può rinnovarla automaticamente e gratis quando, prima della scadenza, il dispositivo e il PC acceso sono sulla stessa Wi-Fi e AltServer è raggiungibile. Se il PC resta spento o lontano per più di sette giorni, l'app smette di aprirsi finché non viene rinnovata. Non cancellare l'icona scaduta: rinnova/installa sopra la stessa app.

## iPhone + iPad: cosa cambia

- La stessa IPA universale si installa con AltStore **su entrambi i dispositivi**; su iPad l'interfaccia usa lo spazio più ampio con nucleo più grande e chat centrata a larghezza leggibile, in verticale e in orizzontale.
- La firma gratuita dura **7 giorni per dispositivo** e ogni dispositivo può avere al massimo **3 app personali** attive con Apple ID gratuito (AltStore stessa conta come una). iPhone e iPad hanno contatori separati.
- Il rinnovo automatico gratuito funziona per ciascun dispositivo quando, prima della scadenza, quel dispositivo è sulla **stessa Wi-Fi del PC Windows acceso con AltServer attivo** e l'aggiornamento in background di AltStore è abilitato. Se un dispositivo resta lontano dal PC per più di sette giorni, solo su quel dispositivo l'app smette di aprirsi finché non viene rinnovata.
- Il login ChatGPT va fatto **separatamente su iPhone e iPad**: ogni installazione genera il proprio `ext_agent_host_id` distinto e salva le proprie credenziali nel proprio Keychain. È il comportamento previsto dal flusso OpenAI per host diversi.
- Per ora **dati e conversazioni sono locali e separati** tra i due dispositivi: nessuna sincronizzazione finché non la aggiungeremo in una fase successiva.
- Per aggiornare, installa la nuova IPA **sopra** quella esistente su ciascun dispositivo, senza cancellare l'app: così dati locali e accesso restano al loro posto.

## Prima prova su iPhone e iPad

1. Apri U_tron e verifica che il nucleo si muova da solo in `IN ATTESA`.
2. Tocca **Continua con ChatGPT**.
3. Accedi con l'account che ha ChatGPT Plus e approva l'uso del piano, se richiesto.
4. Verifica che Safari torni all'app e che lo stato diventi **CHATGPT PLUS COLLEGATO**.
5. Invia un messaggio semplice, per esempio: `Ciao, rispondi con una frase breve.`
6. Verifica che il testo arrivi progressivamente e che il nucleo passi a `ELABORAZIONE` e poi `RISPOSTA`.
7. Prova i selettori U_tron, ChatGPT e Insieme.

Se qualcosa fallisce, annota il messaggio d'errore esatto e il passaggio in cui compare. Non inviare mai token, codici OAuth o password in chat.

## Aggiornare senza perdere i dati

- Mantieni lo stesso bundle ID: `com.yuripannaccio.utron`.
- Installa la nuova IPA **sopra** quella esistente con AltStore.
- Non cancellare l'app dal dispositivo: cancellarla può eliminare dati locali e impostazioni.
- Le credenziali stanno nel Keychain; conversazioni e memoria future andranno salvate localmente con migrazioni versionate quando aggiungeremo la persistenza completa.

In questa prima prova le conversazioni restano solo in memoria durante l'uso dell'app: la cronologia persistente è una fase successiva.

## Privacy e costi

- Nessun server personale, nessun database remoto e nessuna pubblicazione dell'app in questa prova.
- Le richieste di inferenza vanno direttamente dal dispositivo a OpenAI dopo l'autorizzazione dell'utente.
- `store=false` viene impostato in ogni richiesta Responses API.
- Il Sign in with ChatGPT non dà accesso alle conversazioni ChatGPT esistenti né al contesto dell'account.
- Nessun costo aggiuntivo è previsto oltre ChatGPT Plus: niente Apple Developer Program, niente crediti API, niente Mac. Restano validi limiti e condizioni del piano Plus e delle funzioni gratuite Apple/GitHub/AltStore.
- Non inserire mai nel repository token, password, chiavi o file di firma. Il `.gitignore` esclude i formati più comuni, ma non sostituisce l'attenzione prima di ogni commit.

## Licenza

MIT. La licenza è pronta nel file `LICENSE`, ma ciò non significa che il progetto sia già stato pubblicato.
