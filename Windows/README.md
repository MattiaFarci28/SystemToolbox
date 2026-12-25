# System Toolbox per Windows

Analisi, pulizia e manutenzione di Windows, con finestra grafica o menu testuale.

## Requisiti

- Windows 10 o 11. PowerShell 5.1 è già incluso.
- Un account amministratore: all'avvio compare la richiesta UAC.

## Avvio

| File | Cosa apre |
|---|---|
| `Toolbox.bat` | la finestra grafica (doppio clic) |
| `Toolbox-Console.bat` | il menu testuale, con le stesse funzioni |

Se rifiuti la richiesta UAC lo strumento lo dice e si ferma.

## Parametri

| Comando | Effetto |
|---|---|
| `Toolbox.bat -DryRun` | simulazione: non modifica nulla |
| `Toolbox.bat -Console` | menu testuale |
| `Toolbox.bat -Auto` | analisi rapida + pulizia sicura + cache DNS, senza domande |
| `Toolbox.bat -Report r.html` | esporta il report (`.html` o `.md`) |
| `Toolbox.bat -Json` | riepilogo JSON |
| `Toolbox.bat -Config file.conf` | usa un altro file di configurazione |
| `Toolbox.bat -Daltonici` / `-NoColor` | colori per daltonici / senza colori |
| `Toolbox.bat -Versione` | mostra la versione |

I parametri si possono combinare, per esempio `-Auto -DryRun`.

## La finestra grafica

- **A sinistra** le operazioni, divise per rischio: sicure, avanzate, con riavvio.
  La casella sul titolo sceglie tutto il gruppo, la freccia mostra la descrizione.
- **A destra** cinque schede:

| Scheda | Cosa mostra |
|---|---|
| Inizio | spazio sul disco, le due analisi, la diagnosi per problema |
| Operazioni | cosa verrà eseguito, l'avanzamento e il risultato di ogni voce |
| Analisi | ciò che merita attenzione, con il pulsante che porta al rimedio, e tutti i controlli |
| Spazio | che cosa occupa il disco: i tuoi file, i programmi, Windows, ciò che si può pulire |
| Testo completo | lo stesso testo della versione da console |

- **Simulazione** (in basso): mostra quanto spazio libera ogni operazione e quali file
  verrebbero cancellati, senza toccare niente.
- **Doppio clic** su un'operazione: la esegue da sola, dopo conferma.
- **Interrompi** si ferma alla fine dell'operazione in corso, mai a metà.
- **Esporta report** salva analisi e operazioni della sessione.
- **Programmi all'avvio** (in alto): apre Impostazioni → App → Avvio.

La finestra ricorda dimensione e ultima selezione, e segue il tema chiaro o scuro di Windows.

### Diagnosi

Parti dal problema, "Internet non va", "il PC è lento" o "il disco è pieno": la diagnosi controlla
solo ciò che lo spiega. Se c'è un'operazione che può aiutare, la seleziona già.

### Monitor risorse

Dice in una frase se c'è un problema, chi lo causa e cosa puoi fare. Sotto, chi sta usando
processore, memoria, disco, rete e scheda grafica; di fianco batteria, connessione e stato del sistema.
Legge soltanto. Non chiude i programmi: per quello apre Gestione attività.

- **Dall'accensione** mostra quanto ha usato ogni programma da quando il PC è acceso: i conti li tiene
  Windows, anche a System Toolbox chiuso. Con l'avvio rapido, "Arresta" non li azzera: lo fa "Riavvia".
- **Adesso** mostra chi sta lavorando in questo momento.
- I grafici partono da quando apri System Toolbox e arrivano a mezz'ora: Windows non conserva
  l'andamento momento per momento. A schermata chiusa legge ogni 15 secondi.
- **Registra da quando entri in Windows**, sotto i grafici, li fa partire dall'accesso a Windows, fino
  a 24 ore. Spento all'inizio; per accenderlo o spegnerlo serve aprire il programma come amministratore.
  Crea in Utilità di pianificazione l'attività *System Toolbox - registro delle risorse*, che all'accesso
  avvia `Registra.ps1` senza finestre: annota processore, memoria, disco, rete e scheda grafica ogni
  30 secondi in `logs\risorse.csv`, senza contattare Internet.
  Misurato: 0,04% del processore e circa 100 MB di memoria. Spegnendolo l'attività e il file spariscono.
  Se sposti la cartella del programma va spento e riacceso.

Non può mostrare:

- i Mbit/s di ogni programma: conta le connessioni aperte;
- la velocità massima della linea: mostra quanto stai usando adesso;
- la temperatura del processore, che su molti PC Windows non legge in modo affidabile.

### Cosa occupa il disco

Si misura con l'analisi completa o dalla scheda Spazio, di solito in meno di un minuto.
Con un disco lento l'analisi si ferma a un minuto e lo dice; dalla scheda Spazio ha fino a quattro minuti. Ogni programma
è sommato ai suoi dati. I file "solo nel cloud" non contano. Il peso di Windows è approssimato:
alcuni file compaiono in più cartelle ma occupano spazio una volta sola.

### Punto di ripristino

| Selezione | Consiglio |
|---|---|
| solo voci sicure | non serve |
| con voci avanzate o con riavvio | consigliato |

## Menu testuale

| Tasto | Voce |
|---|---|
| 1 | Analisi completa |
| 2 | Analisi rapida |
| 3 | Pulizia sicura |
| 4 | Pulizia avanzata |
| 5 | Rete: refresh leggero (nessun riavvio) |
| 6 | Rete: reset completo (**richiede riavvio**) |
| 7 | Integrità del sistema: punto di ripristino, TRIM, SFC, DISM |
| 8 | Manutenzione consigliata (3 + cache DNS) |
| 9 | Selezione personalizzata |
| A | Aggiorna tutto: Windows Update e applicazioni |
| D | Diagnosi guidata |
| V | Programmi all'avvio: elenco, poi Impostazioni di Windows |
| L | Apri la cartella dei log |
| S | Simulazione sì/no |
| 0 | Esci |

## Operazioni

### Pulizia

| Livello | Operazione | Tempo | Note |
|---|---|---|---|
| sicuro | Temp utente corrente | 20 s | restano i file dell'ultimo giorno |
| sicuro | Temp di sistema | 15 s | `C:\Windows\Temp`; restano i file dell'ultimo giorno |
| sicuro | Temp e cache di tutti i profili | 30 s | esclusi i profili di servizio; in Temp restano i file dell'ultimo giorno |
| sicuro | Cestino (tutti i dischi) | 15 s | dell'utente che avvia lo strumento |
| sicuro | Segnalazioni errori (WER) | 5 s | |
| sicuro | Dump di crash e minidump | 5 s | |
| sicuro | Cache Delivery Optimization | 10 s | |
| avanzato | Cache dei font | 20 s | ferma per pochi secondi il servizio FontCache |
| avanzato | Cache dei browser | 45 s | solo cache: non cronologia, password o preferiti |
| avanzato | Cache delle applicazioni | 1 min | Teams, Discord, Spotify, app dello Store |
| avanzato | Cache degli strumenti di sviluppo | 1,5 min | npm, pip, Yarn, NuGet, Gradle |
| avanzato | Cache miniature e icone | 25 s | riavvia Esplora risorse |
| avanzato | Cache di Windows Update | 1 min | |
| avanzato | Installazione precedente (Windows.old) | 6–14 min | toglie la possibilità di tornare alla versione precedente |
| avanzato | Compattazione componenti (DISM) | 9–21 min | non interrompibile |

### Rete

| Livello | Operazione | Tempo |
|---|---|---|
| sicuro | Svuota cache DNS | immediato |
| sicuro | Svuota cache ARP | immediato |
| sicuro | Rinnova indirizzo IP | 25 s |
| sicuro | Registrazione DNS | 5 s |
| riavvio | Reset Winsock | immediato |
| riavvio | Reset TCP/IP (azzera IP statici) | 10 s |
| riavvio | Reset IPv6 | 10 s |

### Manutenzione

| Livello | Operazione | Tempo | Note |
|---|---|---|---|
| sicuro | Crea punto di ripristino | 50 s | |
| sicuro | Ottimizzazione unità (TRIM) | 1,5 min | solo SSD, non è una deframmentazione |
| avanzato | Verifica file di sistema (SFC) | 9–21 min | |
| avanzato | Riparazione immagine (DISM) | 12–28 min | serve Internet |

### Aggiornamenti

| Livello | Operazione | Tempo | Note |
|---|---|---|---|
| avanzato | Installa gli aggiornamenti di Windows | 9–21 min | mostra l'elenco prima; può richiedere il riavvio |
| avanzato | Aggiorna le applicazioni (winget) | 10 min | mostra l'elenco prima; quelle in `app_escluse` restano ferme |

### Insiemi predefiniti

| Insieme | Contenuto | Tempo |
|---|---|---|
| Consigliata | pulizia sicura + cache DNS | ~2 min |
| Pulizia sicura | le 7 voci `[sicuro]` di pulizia | ~2 min |
| Pulizia avanzata | le 8 voci `[avanzato]` di pulizia | 18–42 min |
| Rete leggera | DNS, ARP, IP, registrazione DNS | ~40 s |
| Rete reset | Winsock, TCP/IP, IPv6 | ~25 s + riavvio |
| Manutenzione | punto di ripristino, TRIM, SFC, DISM | 22–52 min |
| Aggiorna tutto | Windows Update + applicazioni | 15–35 min |

**Rete leggera** serve quando qualcosa non va: rinnovare l'indirizzo fa cadere la rete per un istante.
**Rete reset** serve solo se nemmeno quella basta.

## Cosa controlla l'analisi

| Sezione | Rapida | Completa |
|---|:---:|:---:|
| Supporto di Windows (aggiornamenti di sicurezza ancora attivi) | ✓ | ✓ |
| Sistema, disco, memoria, processi, servizi | ✓ | ✓ |
| Sicurezza: Defender, firewall, crittografia, UAC | ✓ | ✓ |
| Batteria, rete, riavvio in sospeso | ✓ | ✓ |
| Alimentazione, salute dei dischi (SMART), connettività | | ✓ |
| Aggiornamenti di Windows, programmi all'avvio | | ✓ |
| Punti di ripristino, driver con errori, manutenzione automatica | | ✓ |
| Spazio recuperabile, errori di sistema, eventi del disco | | ✓ |
| Backup: Cronologia file e OneDrive | | ✓ |
| Che cosa occupa il disco, cartelle e file più grandi | | ✓ |

Alla fine, **Cosa merita attenzione** elenca solo ciò che richiede una scelta, e
**Novità dall'ultima analisi** mostra cosa è comparso o sparito rispetto alla volta prima.
La salute dei dischi viene confrontata con le analisi precedenti: se usura o errori
aumentano, compare un avviso prima che lo stato SMART diventi critico.

## Programmi all'avvio

Il tasto V li elenca, attivi e spenti. Per spegnerli o riattivarli il tool apre
Impostazioni → App → Avvio, la pagina che Microsoft documenta per farlo: il formato del
registro in cui Windows salva questa scelta non è documentato, quindi il tool lo legge e basta.

## Configurazione

Copia `Toolbox.conf.esempio` in `Toolbox.conf`.

| Chiave | Predefinito | A cosa serve |
|---|---|---|
| `disco_avviso` / `disco_critico` | 80 / 90 | % di disco pieno per avviso e allarme |
| `ram_critica` | 90 | % di RAM in uso per l'allarme |
| `swap_avviso_mb` | 1024 | MB di file di paging in uso per l'avviso |
| `avvii_avviso` | 12 | programmi all'avvio oltre cui avvisare |
| `uptime_avviso_giorni` | 7 | giorni di accensione oltre cui suggerire il riavvio |
| `log_da_conservare` | 15 | quanti log tenere |
| `analisi_aggiornamenti` | si | `no` salta la ricerca degli aggiornamenti (la parte più lenta) |
| `backup_avviso_giorni` | 7 | giorni oltre cui un backup è considerato vecchio |
| `app_escluse` | (vuoto) | applicazioni da non aggiornare, per identificativo winget |
| `colori` | auto | `auto`, `si`, `no`, `daltonici` |
| `tema` | auto | `auto`, `chiaro`, `scuro` |

## Da sapere

- Se parte in un PowerShell a 32 bit si riavvia da solo a 64 bit, mantenendo tutti i parametri.
- I servizi fermati da un'operazione vengono riportati allo stato di prima.
- Le conferme arrivano sempre prima di iniziare, mai a metà lavoro.
- In modalità automatica compare una notifica di Windows solo se ci sono problemi **nuovi**
  rispetto all'esecuzione precedente: ripetere ogni settimana le stesse cose le fa ignorare.
- Gli aggiornamenti accettano le licenze come fa Windows Update automatico. Quelli che
  chiedono un'interazione vengono saltati e segnalati.

## Collaudo

```bash
powershell -ExecutionPolicy Bypass -File "test\Collaudo.ps1"
```

247 controlli. Non toccano il sistema: usano cartelle e una chiave di registro di prova, poi rimosse.
Lo strumento è stato provato anche su un PC Windows reale.

## File

```
Toolbox.bat            avvio grafico
Toolbox-Console.bat    avvio con menu testuale
Toolbox.ps1            menu e orchestrazione
Toolbox.conf.esempio   configurazione d'esempio
icona.ico              icona della finestra
lib\                   motore, operazioni, analisi, interfacce
test\Collaudo.ps1      suite di collaudo
test\Foto.ps1          immagini della finestra in ogni situazione, senza aprirla
logs\                  log delle sessioni
```
