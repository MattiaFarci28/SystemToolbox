# Prove su computer veri

Il collaudo automatico su GitHub esegue già davvero, su Windows, macOS e Ubuntu, le operazioni
di pulizia e manutenzione, l'analisi completa e la modalità automatica. Su Fedora e Arch prova
anche il gestore pacchetti vero.

Qui resta solo quello che GitHub non può provare: finestre e clic, password e UAC, rete,
punto di ripristino, i tuoi dispositivi e i tuoi dati.

Spunta la colonna ✓ se va come scritto. **Se qualcosa va diversamente**, annota:

1. il numero della prova;
2. il messaggio esatto, o una foto dello schermo;
3. il file di log più recente nella cartella `logs/` della versione che stai provando.

---

## Windows

Apri `Windows\Toolbox.bat` con doppio clic.

| # | Cosa fai | Cosa deve succedere | ✓ |
|---|---|---|:---:|
| W1 | Apri lo strumento | compare la richiesta UAC; se la rifiuti, lo strumento lo dice e si ferma | |
| W2 | **Analisi completa** | la percentuale del disco è quella di Esplora risorse (clic destro su C: → Proprietà) | |
| W3 | Seleziona **Crea punto di ripristino** → **Esegui**, poi rifallo subito | la prima volta "creato"; la seconda resta verde e, nei dettagli, dice che vale quello creato prima, con data e ora | |
| W4 | Seleziona 3-4 operazioni sicure → **Esegui** → subito **Interrompi** | finisce l'operazione in corso, poi si ferma e dice quante non sono state eseguite | |
| W5 | Rilancia la stessa selezione e, durante il lavoro, chiudi la finestra con la X | chiede conferma; la finestra **non** si blocca; si chiude da sola appena finisce l'operazione in corso | |
| W6 | Durante un'**analisi** guarda in basso a destra | **Esegui** è grigio e **Interrompi** non c'è | |
| W7 | Spunta solo il gruppo **Sicure** di Rete → **Esegui** | la rete cade per un istante e torna; esito OK | |
| W8 | **Programmi all'avvio** (pulsante in alto e tasto V) | si apre Impostazioni → App → Avvio; nella console l'elenco mostra lo stesso stato attivo/spento di quella pagina | |
| W9 | Con **Simulazione** accesa, seleziona **Aggiorna le applicazioni (winget)** → **Esegui** | compare l'elenco delle applicazioni da aggiornare, senza installare niente | |
| W10 | Dopo un'analisi premi **Esporta report** e salvalo | il file si apre e contiene l'analisi appena fatta | |
| W11 | Accendi **Simulazione** con la selezione consigliata → **Simula**, poi **Mostra i file** | compaiono lo spazio di ogni voce e i file; nel cestino e nella cartella temporanea non manca niente | |
| W12 | **Monitor risorse**: guarda Processore con **Dall'accensione**, poi **Adesso**, poi Memoria e Rete | si apre già con i dati; "Adesso" è simile a Gestione attività; **Torna alle operazioni** riporta dov'eri | |
| W13 | Scheda **Spazio** → **Misura di nuovo** | in meno di quattro minuti mostra che cosa occupa il disco; premendo un file grande si apre la sua cartella | |
| W14 | Stacca l'alimentatore con il monitor aperto (solo portatili) | la batteria passa a "in uso" e dopo poco compare quanto dura | |
| W15 | Stringi la finestra al minimo, poi trascina il divisorio | niente testi tagliati o fuori dal bordo | |
| W16 | Da amministratore: **Monitor risorse** → accendi **Registra da quando entri in Windows**. Esci da Windows e rientra, aspetta qualche minuto, poi apri il programma | nessuna finestra all'accesso; il grafico è intitolato "Dalle" con l'ora d'ingresso e parte da lì; spegnendolo l'attività sparisce da Utilità di pianificazione | |
| W17 | Lascia aperto **Monitor risorse**, metti il PC in sospensione per qualche minuto e risveglialo | entro un minuto carica, alimentatore e grafici tornano uguali a quelli di Windows | |

---

## macOS

Nel Terminale, dentro la cartella `macOS`.

| # | Cosa fai | Cosa deve succedere | ✓ |
|---|---|---|:---:|
| M1 | `./toolbox.command` → **2** (analisi rapida) | la percentuale del disco è vicina a quella di Impostazioni di Sistema → Generali → Archiviazione (non un valore bassissimo tipo 2%) | |
| M2 | **3** (pulizia sicura) | chiede la password una volta sola; esito OK o PARZIALE | |
| M3 | **5** (manutenzione rete) | si aprono le Impostazioni di Sistema con i passi per "Rinnova DHCP assegnato". Con indirizzo impostato a mano deve dire "non usa DHCP: non toccato" | |
| M4 | **B** (backup di iPhone e iPad) | elenca i backup con nome, data e dimensione; premi INVIO senza scegliere niente | |
| M5 | **V** (programmi all'avvio) | elenca agenti e servizi di terze parti; premi INVIO senza scegliere niente | |
| M6 | `./crea-app.command`, poi apri **System Toolbox.app** | l'app compare con il logo e apre il Terminale con il menu | |
| M7 | Esporta i manuali dei comandi Apple con il comando che ti ho dato in chat, e copia la cartella `man-macos` nel progetto sul PC | ci sono circa 30 file `.txt` | |

---

## Ubuntu e Lubuntu

Da un terminale, nella cartella `Linux Ubuntu`. Ripeti la sezione su entrambi.

| # | Cosa fai | Cosa deve succedere | ✓ |
|---|---|---|:---:|
| L1 | `./toolbox.sh` → **3** (pulizia sicura) | chiede la password una volta sola; esito OK o PARZIALE | |
| L2 | **5** (manutenzione rete) | la rete cade per un paio di secondi e torna; compare "Indirizzo attivo" | |
| L3 | `./toolbox-gui.sh` → analisi rapida | la finestra mostra il risultato; il nome del sistema in alto si legge bene | |
| L4 | Dalla finestra grafica avvia 3-4 operazioni sicure e chiudi la finestra di avanzamento con la X | il lavoro si ferma dopo l'operazione in corso; il riepilogo mostra quelle eseguite | |
| L5 | `./installa-scorciatoie.sh`, poi cerca **System Toolbox** nel menu applicazioni | la voce c'è, con il logo, e si apre | |
