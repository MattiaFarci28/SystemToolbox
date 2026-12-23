# System Toolbox per Linux

Analisi, pulizia e manutenzione di Linux, dal terminale o con finestre grafiche.
Pensato per Ubuntu, funziona anche su altre distribuzioni, in WSL e nei container.

## Requisiti

- bash 4 o successivo (presente su ogni distribuzione recente).
- Supporto completo su Ubuntu, Debian e derivate (Kubuntu, Lubuntu, Mint…).
- Supporto base su Fedora, Arch e openSUSE (vedi [Distribuzioni](#distribuzioni)).
- Per le finestre grafiche: `zenity` (`sudo apt install zenity`).

## Avvio

```bash
cd ~/Desktop/SystemToolbox/"Linux Ubuntu"
chmod +x *.sh
./toolbox.sh --dry-run
```

Se il Desktop si chiama `~/Scrivania`, usa quel percorso. Il `chmod` serve una volta sola.

**Non usare `sudo`**: la password viene chiesta da sola, una volta, solo se serve.

### Finestre grafiche

```bash
./toolbox-gui.sh
```

Aprila **da un terminale**: è lì che `sudo` chiede la password.
Aperta dal menu applicazioni, le operazioni che richiedono la password non vengono eseguite.

### Voce nel menu applicazioni

```bash
./installa-scorciatoie.sh
```

Aggiunge la voce **System Toolbox** con il logo, il comando `system-toolbox` e il completamento dei parametri.
Lavora solo nella tua cartella personale. Si toglie con `./installa-scorciatoie.sh --rimuovi`.

## Parametri

| Comando | Effetto |
|---|---|
| `./toolbox.sh --dry-run` | simulazione: non modifica nulla |
| `./toolbox.sh --auto` | analisi rapida + manutenzione consigliata, senza domande |
| `./toolbox.sh --report r.html` | esporta il report (`.html` o `.md`) |
| `./toolbox.sh --json` | riepilogo JSON |
| `./toolbox.sh --config file` | usa un altro file di configurazione |
| `--daltonici` / `--no-color` | colori per daltonici / senza colori |
| `--emoji` | simboli di stato con le emoji |
| `--versione` / `--help` | versione / elenco dei parametri |

## Menu

| Tasto | Voce |
|---|---|
| 1 | Analisi completa |
| 2 | Analisi rapida |
| 3 | Pulizia sicura |
| 4 | Pulizia avanzata |
| 5 | Manutenzione rete |
| 6 | Riavvia gestione di rete (la connessione cade per qualche secondo) |
| 7 | Aggiornamenti del sistema |
| 8 | Riparazione e disco |
| 9 | Manutenzione consigliata (3 + DNS) |
| D | Diagnosi guidata |
| P | Selezione personalizzata |
| L | Percorso della cartella dei log |
| S | Simulazione sì/no |
| 0 | Esci |

## Operazioni

### Pulizia

| Livello | Operazione | Tempo | Note |
|---|---|---|---|
| sicuro | Cache del gestore pacchetti | 20 s | |
| sicuro | Riduci il registro di sistema | 20 s | tiene gli ultimi 14 giorni |
| sicuro | Miniature | 15 s | |
| sicuro | Cestino | 15 s | |
| avanzato | Cache utente | 40 s | `~/.cache`; chiudi prima i programmi |
| avanzato | Pacchetti non più necessari | 1 min | mostra l'elenco prima |
| avanzato | Revisioni snap superate | 1,5 min | spesso diversi GB |
| avanzato | Kernel vecchi | 1,5 min | non tocca mai quello in uso né il più recente |
| avanzato | Runtime Flatpak inutilizzati | 1 min | |
| avanzato | Spazio di Docker | 1,5 min | solo se sai cosa hai in Docker |
| avanzato | Cache degli strumenti di sviluppo | 1 min | npm, pip, Yarn, Gradle |

### Rete

| Livello | Operazione | Tempo |
|---|---|---|
| sicuro | Svuota la cache DNS | 10 s |
| sicuro | Rinnova indirizzo IP | 30 s |
| avanzato | Riavvia la gestione di rete | 30 s |

### Manutenzione

| Livello | Operazione | Tempo | Note |
|---|---|---|---|
| avanzato | Aggiorna i pacchetti | 10 min | mostra l'elenco prima |
| avanzato | Aggiornamento completo | 9–21 min | **può rimuovere pacchetti**: le rimozioni sono mostrate a parte |
| avanzato | Aggiorna gli snap | 5 min | |
| avanzato | Aggiorna le app Flatpak | 5 min | |
| avanzato | Ripara i pacchetti danneggiati | 2 min | non rimuove mai pacchetti: se servirebbe, si ferma e li elenca |
| sicuro | TRIM del disco | 1 min | solo SSD, non è una deframmentazione |
| avanzato | Correggi `pam_lastlog` obsoleto | 10 s | controlla prima e fa una copia di sicurezza |

Durante gli aggiornamenti compare una barra di avanzamento.

### Insiemi predefiniti

| Insieme | Contenuto | Tempo |
|---|---|---|
| Consigliata | pulizia sicura + DNS | ~1 min |
| Pulizia sicura | le 4 voci `[sicuro]` di pulizia | ~1 min |
| Pulizia avanzata | cache utente, orfani, snap, kernel, Flatpak, cache di sviluppo | ~7 min |
| Manutenzione rete | DNS + rinnovo IP | ~40 s |
| Aggiornamenti | pacchetti, aggiornamento completo, snap, Flatpak | 21–49 min |
| Riparazione e disco | TRIM, riparazione pacchetti, PAM | ~3 min |

Docker si sceglie solo dalla selezione personalizzata (`P`).

### Diagnosi guidata (tasto D)

Parti dal problema, "Internet non va", "il computer è lento" o "il disco è pieno": la diagnosi
controlla solo ciò che lo spiega, un passo alla volta, e propone l'operazione utile se c'è.
È anche nel menu delle finestre grafiche.

## Cosa controlla l'analisi

| Sezione | Rapida | Completa |
|---|:---:|:---:|
| Supporto della distribuzione | ✓ | ✓ |
| Sistema, disco, memoria e swap, processi | ✓ | ✓ |
| Servizi systemd falliti, rete | ✓ | ✓ |
| Tempo di avvio e servizi più lenti | | ✓ |
| Aggiornamenti disponibili e di sicurezza | | ✓ |
| Kernel installati, registro di sistema, snap | | ✓ |
| Salute del disco (SMART), temperature, firewall | | ✓ |
| Servizi da riavviare dopo un aggiornamento (needrestart) | | ✓ |
| Spazio recuperabile | | ✓ |
| Backup: Timeshift e Backup di Ubuntu (Déjà Dup) | | ✓ |
| Cartelle e file più grandi della cartella personale | | ✓ |

Alla fine, **Novità dall'ultima analisi** mostra cosa è comparso o sparito rispetto alla volta prima.
La salute dei dischi viene confrontata con le analisi precedenti: se usura o errori aumentano,
compare un avviso prima che lo stato SMART diventi critico.

## Distribuzioni

| | APT | DNF | pacman | zypper |
|---|:---:|:---:|:---:|:---:|
| Pulizia cache pacchetti | ✓ | ✓ | ✓ | ✓ |
| Aggiornamenti | ✓ | ✓ | ✓ | ✓ |
| Rimozione pacchetti orfani | ✓ | ✓ | ✓ | |
| Riparazione pacchetti | ✓ | solo controllo | solo controllo | solo controllo |
| Conteggio aggiornamenti di sicurezza | ✓ | ✓ | | ✓ |
| Rimozione kernel vecchi | ✓ | | | |

Su openSUSE l'aggiornamento completo va lanciato a mano (`sudo zypper dist-upgrade`), per leggere prima cosa rimuove.

APT è stato provato su un PC reale. DNF e pacman vengono provati a ogni modifica, con i comandi veri,
in container Fedora e Arch su GitHub. zypper è scritto ma mai eseguito.

## Configurazione

Copia `toolbox.conf.esempio` in `toolbox.conf`.

| Chiave | Predefinito | A cosa serve |
|---|---|---|
| `disco_avviso` / `disco_critico` | 80 / 90 | % di disco pieno per avviso e allarme |
| `ram_critica` | 90 | % di RAM in uso per l'allarme |
| `swap_avviso_mb` | 1024 | MB di swap in uso per l'avviso |
| `uptime_avviso_giorni` | 7 | giorni di accensione oltre cui suggerire il riavvio |
| `log_da_conservare` | 15 | quanti log tenere |
| `colori` | auto | `auto`, `si`, `no`, `daltonici` |
| `cornici` | ascii | `utf8` per linee e barre continue |
| `simboli` | ascii | `emoji` per i simboli di stato |
| `avanzamento` | si | barra durante gli aggiornamenti |
| `analisi_aggiornamenti` | si | `no` salta la ricerca degli aggiornamenti |
| `cache_aggiornamenti_ore` | 6 | per quante ore riusare quella ricerca |
| `misura_max_secondi` | 12 | tempo massimo per misurare una cartella |
| `conferme_grafiche` | no | `si` chiede conferma con una finestra |
| `notifica_fine` | si | notifica quando finisce |
| `backup_avviso_giorni` | 7 | giorni oltre cui un backup è considerato vecchio |

Non usate su Linux: `avvii_avviso` (conta il tempo di avvio), `app_escluse` (i pacchetti si tengono fermi con `apt-mark hold`), `ridimensiona_terminale`.

## Da sapere

- **WSL e container**: kernel, dischi e rete appartengono al sistema che li ospita.
  Le parti che non hanno senso vengono saltate e dichiarate.
- L'aggiornamento completo può rimuovere pacchetti: leggi sempre l'elenco prima di confermare.
- La correzione `pam_lastlog` interviene solo se il modulo manca davvero (Ubuntu 24.04 e successive).
- In modalità automatica la notifica compare solo se ci sono problemi **nuovi** rispetto all'esecuzione precedente.
- Timeshift salva il sistema, ma di norma esclude la cartella personale: per i documenti serve Backup (Déjà Dup).

## Collaudo

```bash
bash test/collaudo.sh
```

185 controlli, non toccano il sistema.
Lo strumento è stato provato anche su un PC Ubuntu reale.
Su GitHub, `test/distro.sh` esegue i veri apt, dnf e pacman in container Ubuntu, Fedora e Arch.

## File

```
toolbox.sh               avvio e menu
toolbox-gui.sh           finestre grafiche
installa-scorciatoie.sh  voce nel menu e comando system-toolbox
toolbox.conf.esempio     configurazione d'esempio
icona.png                logo per la voce di menu
lib/                     motore, operazioni, analisi, interfaccia
test/collaudo.sh         suite di collaudo
logs/                    log delle sessioni
```
