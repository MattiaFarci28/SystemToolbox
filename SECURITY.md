# Sicurezza

System Toolbox lavora con i privilegi di amministratore: le segnalazioni di sicurezza sono benvenute.

## Segnalare un problema

Usa **Security → Report a vulnerability** in questa pagina di GitHub: la segnalazione resta privata.
Se il pulsante non c'è, apri una Issue **senza i dettagli** e chiedi un contatto riservato.

Indica la versione (`-Versione` su Windows, `--versione` su macOS e Linux), il sistema operativo
e i passi per riprodurre il problema.

## Versioni seguite

Le correzioni arrivano solo nell'ultima versione pubblicata.

## Come si protegge lo strumento

- Non invia dati a nessuno. Contatta Internet solo per gli aggiornamenti e per le prove di rete.
- Il file di configurazione viene solo letto, mai eseguito.
- La pulizia non segue i collegamenti: non può uscire dalla cartella che sta svuotando.
- Per l'esecuzione automatica su Windows va copiato in `C:\Program Files`:
  il motivo è in [PIANIFICAZIONE.md](PIANIFICAZIONE.md).
