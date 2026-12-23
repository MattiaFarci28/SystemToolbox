#!/bin/bash
# ============================================================
#   common.sh - Infrastruttura condivisa
#
#   Questo file e' IDENTICO nei due progetti shell (macOS e
#   Linux), come ui.sh: contiene solo cio' che non dipende dal
#   sistema operativo. Se lo modifichi in uno, copialo
#   nell'altro.
#
#   Contiene: versione, configurazione, formattazione, codici di
#   uscita, prefetch parallelo, esportazione del report,
#   modalita' JSON e confronto con l'esecuzione precedente.
#
#   Compatibile bash 3.2 (macOS): niente array associativi,
#   niente ${var,,}, niente mapfile.
# ============================================================

TB_VERSIONE="1.2.0"

# ============================================================
#   CODICI DI USCITA
#   0 = tutto a posto
#   1 = rilevati avvisi, oppure operazioni con esito parziale
#   2 = criticita': operazione fallita o problema grave
#   Servono a chi lo lancia da uno script o da un'utilita' di
#   pianificazione, che altrimenti non ha modo di sapere com'e'
#   andata senza leggere il log.
# ============================================================
TB_EXIT=0
exit_avviso()  { [ "$TB_EXIT" -lt 1 ] && TB_EXIT=1; return 0; }
exit_critico() { TB_EXIT=2; return 0; }

# ============================================================
#   CONFIGURAZIONE
#   Le soglie erano costanti sparse nel codice. Ora hanno un
#   valore predefinito qui e si possono cambiare da file, senza
#   toccare gli script.
#
#   Il file NON viene eseguito con "source": si legge riga per
#   riga accettando solo chiavi note. Un file di configurazione
#   non deve poter eseguire comandi.
# ============================================================
CFG_disco_avviso=80
CFG_disco_critico=90
CFG_ram_critica=90
CFG_swap_avviso_mb=1024
CFG_avvii_avviso=12
CFG_uptime_avviso_giorni=7
CFG_log_da_conservare=15
CFG_colori=auto
CFG_cornici=ascii              # ascii | utf8
CFG_analisi_aggiornamenti=si   # si | no
CFG_cache_aggiornamenti_ore=6
CFG_misura_max_secondi=12
CFG_conferme_grafiche=no       # si = finestre di dialogo per le conferme
CFG_notifica_fine=si
CFG_ridimensiona_terminale=no
CFG_simboli=ascii              # ascii | emoji
CFG_avanzamento=si             # barra durante le operazioni lunghe
CFG_backup_avviso_giorni=7     # backup piu' vecchio di cosi' = avviso
CFG_app_escluse=""             # programmi da non aggiornare, separati da virgola

cfg_load() {
    local f="$1"
    [ -f "$f" ] || return 0
    local riga k v
    # Il file viene solo LETTO: ogni valore e' confrontato con quelli
    # ammessi e scartato se non va bene. Nessuna riga viene eseguita.
    while IFS= read -r riga || [ -n "$riga" ]; do
        # Un file salvato su Windows ha "\r" a fine riga: senza toglierlo
        # i numeri non verrebbero riconosciuti e la riga ignorata.
        riga=${riga%$'\r'}
        case "$riga" in ''|'#'*) continue ;; esac
        case "$riga" in *=*) ;; *) continue ;; esac
        k=${riga%%=*}
        v=${riga#*=}
        v=${v%%#*}
        # spazi ai bordi via, senza chiamare processi esterni
        while case "$k" in ' '*) k=${k# }; true;; *) false;; esac; do :; done
        while case "$k" in *' ') k=${k% }; true;; *) false;; esac; do :; done
        while case "$v" in ' '*) v=${v# }; true;; *) false;; esac; do :; done
        while case "$v" in *' ') v=${v% }; true;; *) false;; esac; do :; done

        case "$k" in
            disco_avviso|disco_critico|ram_critica|swap_avviso_mb|avvii_avviso|uptime_avviso_giorni|log_da_conservare|cache_aggiornamenti_ore|misura_max_secondi|backup_avviso_giorni)
                # Solo cifre, al massimo 9 (niente numeri enormi), e senza
                # zeri iniziali: per bash "08" sarebbe un numero ottale non valido.
                case "$v" in ''|*[!0-9]*|??????????*) continue ;; esac
                printf -v "CFG_$k" '%s' "$((10#$v))" ;;
            colori)
                case "$v" in auto|si|no|daltonici) printf -v "CFG_$k" '%s' "$v" ;; esac ;;
            cornici)
                case "$v" in ascii|utf8) printf -v "CFG_$k" '%s' "$v" ;; esac ;;
            simboli)
                case "$v" in ascii|emoji) printf -v "CFG_$k" '%s' "$v" ;; esac ;;
            analisi_aggiornamenti|conferme_grafiche|notifica_fine|ridimensiona_terminale|avanzamento)
                case "$v" in si|no) printf -v "CFG_$k" '%s' "$v" ;; esac ;;
            app_escluse)
                # Solo i caratteri dei nomi dei pacchetti: il valore finisce
                # in una riga di comando e non deve poterla alterare.
                case "$v" in *[!A-Za-z0-9._+@,\ -]*) continue ;; esac
                CFG_app_escluse="$v" ;;
            *) : ;;   # chiave sconosciuta: ignorata di proposito
        esac
    done < "$f"
    return 0
}

# ============================================================
#   FORMATTAZIONE
#   Prima ogni chiamata avviava un processo awk. In
#   un'esecuzione completa sono centinaia di processi, e su
#   hardware datato si sentono. Qui e' tutta aritmetica di bash.
# ============================================================
format_bytes() {
    local b="${1:-0}" segno="" i f
    case "$b" in ''|*[!0-9-]*) b=0 ;; esac
    if [ "$b" -lt 0 ]; then segno="-"; b=$(( 0 - b )); fi
    if   [ "$b" -ge 1073741824 ]; then
        i=$(( b / 1073741824 )); f=$(( (b % 1073741824) * 100 / 1073741824 ))
        printf '%s%d.%02d GB\n' "$segno" "$i" "$f"
    elif [ "$b" -ge 1048576 ]; then
        i=$(( b / 1048576 ));    f=$(( (b % 1048576) * 10 / 1048576 ))
        printf '%s%d.%d MB\n' "$segno" "$i" "$f"
    elif [ "$b" -ge 1024 ]; then
        printf '%s%d KB\n' "$segno" $(( b / 1024 ))
    else
        printf '%s%d B\n' "$segno" "$b"
    fi
}

format_stima() {
    local s="${1:-0}" m a b
    case "$s" in ''|*[!0-9]*) s=0 ;; esac
    [ "$s" -le 5 ]  && { echo "immediato"; return; }
    [ "$s" -lt 60 ] && { echo "circa $s secondi"; return; }
    if [ "$s" -ge 900 ]; then
        # Sopra il quarto d'ora una forbice e' piu' onesta di un
        # numero secco: SFC, DISM e simili variano molto.
        a=$(( (s * 6 / 10 + 30) / 60 ))
        b=$(( (s * 14 / 10 + 30) / 60 ))
        echo "da $a a $b minuti"
        return
    fi
    m=$(( (s + 30) / 60 ))
    [ "$m" -le 1 ] && { echo "circa 1 minuto"; return; }
    echo "circa $m minuti"
}

format_durata() {
    local s="${1:-0}"
    case "$s" in ''|*[!0-9]*) s=0 ;; esac
    [ "$s" -lt 60 ] && { echo "${s}s"; return; }
    echo "$(( s / 60 ))m $(( s % 60 ))s"
}

# ============================================================
#   PREFETCH PARALLELO
#   I comandi lenti e indipendenti vengono avviati in
#   sottoprocessi all'inizio dell'analisi; quando la sezione
#   corrispondente arriva, il risultato e' gia' pronto.
#   Le sezioni restano in ordine: si parallelizza la raccolta,
#   non il rendering.
# ============================================================
TB_CACHE=""

# Cartella creata con mktemp: nome casuale, creazione atomica,
# accessibile solo all'utente. Con un nome prevedibile e mkdir -p
# un altro utente avrebbe potuto crearla prima, falsare i risultati
# dell'analisi o predisporre collegamenti verso file altrui.
# Se mktemp fallisce la raccolta in parallelo resta spenta: ogni
# sezione esegue il proprio comando direttamente, come prima.
prefetch_init() {
    TB_CACHE=$(mktemp -d "${TMPDIR:-/tmp}/toolbox_cache.XXXXXXXX" 2>/dev/null) || TB_CACHE=""
    return 0
}

prefetch_cleanup() {
    [ -n "$TB_CACHE" ] && [ -d "$TB_CACHE" ] && rm -rf "$TB_CACHE" 2>/dev/null
    return 0
}

# prefetch_start <chiave> <comando...>
prefetch_start() {
    [ -z "$TB_CACHE" ] && return 0
    local k="$1"; shift
    ( "$@" > "$TB_CACHE/$k.parziale" 2>/dev/null
      mv "$TB_CACHE/$k.parziale" "$TB_CACHE/$k" 2>/dev/null ) &
    return 0
}

# prefetch_get <chiave> [secondi di attesa]
# Se la chiave non e' stata avviata o scade l'attesa, non
# restituisce nulla: chi chiama deve gestire il caso vuoto.
prefetch_get() {
    local k="$1" attesa="${2:-90}" f i=0
    [ -z "$TB_CACHE" ] && return 0
    f="$TB_CACHE/$k"
    while [ ! -f "$f" ] && [ "$i" -lt $(( attesa * 10 )) ]; do
        sleep 0.1
        i=$(( i + 1 ))
    done
    [ -f "$f" ] && cat "$f"
    return 0
}

# ============================================================
#   MISURA CON BUDGET DI TEMPO
#
#   du deve attraversare tutto l'albero: su un backup di iPhone
#   da decine di GB, e a maggior ragione su un disco meccanico,
#   puo' richiedere minuti. Un'analisi che si blocca senza dire
#   niente e' peggio di un numero dichiarato come parziale.
#
#   Il trucco per avere comunque un valore utile: "du -d 1"
#   stampa una riga per ogni figlio diretto man mano che li
#   completa. Se il tempo scade, la somma dei figli gia' emessi
#   e' un limite inferiore corretto, senza doppi conteggi.
#
#   Restituisce "byte|parziale" (parziale = 1 se interrotta).
# ============================================================
bytes_of_path_limitato() {
    local p="$1" secondi="${2:-$CFG_misura_max_secondi}"
    [ -z "$secondi" ] && secondi=12
    if [ ! -e "$p" ]; then echo "0|0"; return 0; fi

    # Cartella temporanea con mktemp, per lo stesso motivo di
    # prefetch_init. Se non si riesce a crearla la misura non si fa:
    # meglio un valore dichiarato parziale che un percorso prevedibile.
    local dir_tmp tmp
    dir_tmp=$(mktemp -d "${TMPDIR:-/tmp}/tb_du.XXXXXXXX" 2>/dev/null) || { echo "0|1"; return 0; }
    tmp="$dir_tmp/du"
    ( du -k -d 1 -- "$p" > "$tmp.parziale" 2>/dev/null; mv "$tmp.parziale" "$tmp.fatto" 2>/dev/null ) &
    local pid=$!

    local i=0
    while [ ! -f "$tmp.fatto" ] && kill -0 "$pid" 2>/dev/null && [ "$i" -lt $(( secondi * 10 )) ]; do
        sleep 0.1
        i=$(( i + 1 ))
    done

    local byte=0 parziale=0
    if [ -f "$tmp.fatto" ]; then
        # L'ultima riga di du -d 1 e' il totale del percorso stesso.
        # du separa dimensione e percorso con una tabulazione: dividendo
        # sugli spazi, un percorso come "Application Support" non
        # corrispondeva mai e la misura completa usciva sempre 0.
        byte=$(awk -F '\t' -v obiettivo="$p" '$2 == obiettivo { t = $1 } END { print (t + 0) * 1024 }' "$tmp.fatto")
        [ -z "$byte" ] && byte=0
    else
        kill "$pid" 2>/dev/null
        parziale=1
        # Somma dei soli figli diretti gia' emessi: non si
        # sovrappongono fra loro, quindi e' un minimo attendibile.
        if [ -f "$tmp.parziale" ]; then
            byte=$(awk -F '\t' -v obiettivo="$p" '$2 != obiettivo { t += $1 } END { print (t + 0) * 1024 }' "$tmp.parziale")
        fi
        [ -z "$byte" ] && byte=0
    fi
    wait "$pid" 2>/dev/null
    rm -rf "$dir_tmp" 2>/dev/null
    echo "${byte}|${parziale}"
}

# ------------------------------------------------------------
#   Somma la dimensione di un elenco di FILE gia' noti.
#   Diversa da bytes_of_path: du su una lista di file non
#   ricorre, quindi non serve un budget di tempo. Si usa quando
#   si sa gia' quali file contano (i .snap di una revisione, i
#   pacchetti in cache) e attraversare l'albero sarebbe tempo
#   sprecato per arrivare allo stesso numero.
#   du e non stat perche' esiste identico su BSD e GNU: stat
#   vorrebbe -c su Linux e -f su macOS.
#   Passando una cartella piatta il comportamento resta utile,
#   ma li' du guarda comunque tutte le voci: va bene per una
#   cartella di archivi, non per un albero profondo.
# ------------------------------------------------------------
bytes_of_files() {
    [ "$#" -eq 0 ] && { echo 0; return 0; }
    local kb
    if [ "$#" -eq 1 ]; then
        kb=$(du -k -- "$1" 2>/dev/null | awk 'END{print $1}')
    else
        kb=$(du -k -c -- "$@" 2>/dev/null | awk 'END{print $1}')
    fi
    case "$kb" in ''|*[!0-9]*) echo 0; return 0 ;; esac
    echo $(( kb * 1024 ))
}

# ------------------------------------------------------------
#   Converte "1.1G", "512M", "4,0K" in byte.
#   Serve per i comandi che rispondono gia' in forma leggibile e
#   sarebbe assurdo rimisurare: journalctl --disk-usage risponde
#   in millisecondi cio' che a du costa l'attraversamento di
#   /var/log/journal.
#   Un solo decimale, che e' quanto quei comandi stampano; bash
#   non ha i numeri con la virgola e non serve fingere di si'.
# ------------------------------------------------------------
umano_in_byte() {
    local v="$1" num unita intero dec mult
    [ -z "$v" ] && { echo 0; return 0; }
    unita=$(printf '%s' "$v" | tr -d '0-9.,')
    num=$(printf '%s' "$v" | tr ',' '.' | tr -cd '0-9.')
    intero=${num%%.*}
    if [ "${num#*.}" = "$num" ]; then dec=0; else dec=$(printf '%s' "${num#*.}" | cut -c1); fi
    case "$intero" in ''|*[!0-9]*) intero=0 ;; esac
    case "$dec"    in ''|*[!0-9]*) dec=0 ;; esac
    case "$unita" in
        K|KB|KiB|k|kB) mult=1024 ;;
        M|MB|MiB|m)    mult=1048576 ;;
        G|GB|GiB|g)    mult=1073741824 ;;
        T|TB|TiB|t)    mult=1099511627776 ;;
        B|'')          mult=1 ;;
        *)             mult=1 ;;
    esac
    echo $(( intero * mult + dec * mult / 10 ))
}

# ============================================================
#   CACHE SU FILE
#   Per i comandi lenti che chiedono anche la rete: il risultato
#   resta valido per qualche ora, cosi' due analisi ravvicinate
#   non ripetono la stessa attesa.
# ============================================================
TB_CACHEDIR=""

cache_init() { TB_CACHEDIR="$1"; mkdir -p "$TB_CACHEDIR" 2>/dev/null; }

# cache_leggi <chiave> <ore_di_validita>
cache_leggi() {
    local k="$1" ore="${2:-6}" f
    [ -z "$TB_CACHEDIR" ] && return 1
    f="$TB_CACHEDIR/$k"
    [ -f "$f" ] || return 1
    local nato ora
    nato=$(head -1 "$f" 2>/dev/null)
    case "$nato" in ''|*[!0-9]*) return 1 ;; esac
    ora=$(date '+%s')
    [ $(( ora - nato )) -ge $(( ore * 3600 )) ] && return 1
    tail -n +2 "$f"
    return 0
}

cache_scrivi() {
    local k="$1"
    [ -z "$TB_CACHEDIR" ] && { cat > /dev/null; return 0; }
    { date '+%s'; cat; } > "$TB_CACHEDIR/$k" 2>/dev/null
    return 0
}

cache_eta_ore() {
    local k="$1" f nato
    [ -z "$TB_CACHEDIR" ] && { echo ""; return; }
    f="$TB_CACHEDIR/$k"
    [ -f "$f" ] || { echo ""; return; }
    nato=$(head -1 "$f" 2>/dev/null)
    case "$nato" in ''|*[!0-9]*) echo ""; return ;; esac
    echo $(( ( $(date '+%s') - nato ) / 3600 ))
}

# ============================================================
#   REPORT
#   Le funzioni ui_* alimentano anche questo buffer, quindi il
#   report nasce dallo stesso codice che disegna a schermo: non
#   c'e' una seconda descrizione da tenere allineata.
# ============================================================
TB_REPORT=""        # percorso del file richiesto con --report
TB_REPBUF=""

# Le righe vanno in un file della cartella temporanea: quelle scritte
# dentro un ciclo in coda a una pipe girano in una sotto-shell, e in
# una variabile andavano perse (sezioni vuote nel report). Senza la
# cartella temporanea si ripiega sulla variabile.
rep_add() {
    [ -z "$TB_REPORT" ] && return 0
    if [ -n "$TB_CACHE" ] && [ -d "$TB_CACHE" ]; then
        printf '%s\n' "$1" >> "$TB_CACHE/report"
    else
        TB_REPBUF="${TB_REPBUF}${1}"$'\n'
    fi
    return 0
}

# Riga di una tabella gia' impaginata: nel report resta a larghezza fissa.
rep_pre() { rep_add "    $1"; }

rep_testo() {
    [ -n "$TB_CACHE" ] && [ -f "$TB_CACHE/report" ] && cat "$TB_CACHE/report"
    printf '%s' "$TB_REPBUF"
}

# Trasforma i caratteri speciali per l'HTML senza processi esterni.
html_escape() {
    local s="$1"
    # Il testo sostitutivo va tra virgolette. Da bash 5.2 l'opzione
    # patsub_replacement, attiva di default, fa valere "&" come "il
    # testo trovato": senza virgolette "<" diventerebbe "<lt;" e il
    # codice HTML passerebbe intatto. Il manuale di bash: le
    # virgolette disattivano questa sostituzione.
    s=${s//&/"&amp;"}
    s=${s//</"&lt;"}
    s=${s//>/"&gt;"}
    printf '%s' "$s"
}

report_write() {
    [ -z "$TB_REPORT" ] && return 0
    local dest="$TB_REPORT"
    case "$dest" in
        *.html|*.htm) report_write_html "$dest" ;;
        *)            report_write_md "$dest" ;;
    esac
}

# Alla chiusura: salva il report e dice dove, o che non c'e'. Il
# messaggio non va su stdout, che con --json contiene solo il JSON.
report_chiudi() {
    [ -z "$TB_REPORT" ] && return 0
    if report_write 2>/dev/null; then
        ui_dim "Report: $TB_REPORT" >&2
    else
        ui_err "Report non salvato, non riesco a scrivere qui: $TB_REPORT" >&2
        log_write "Report non salvato: $TB_REPORT" "FAIL"
    fi
    return 0
}

report_write_md() {
    {
        printf '# System Toolbox - report\n\n'
        printf -- '- Versione strumento: %s\n' "$TB_VERSIONE"
        printf -- '- Data: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
        printf -- '- Sistema: %s\n' "$TB_SISTEMA"
        printf -- '- Esito: %s\n\n' "$(esito_testo)"
        printf -- '---\n\n'
        rep_testo
    } > "$1" 2>/dev/null
}

report_write_html() {
    local riga
    {
        cat <<'INTESTAZIONE'
<!doctype html>
<meta charset="utf-8">
<title>System Toolbox - report</title>
<style>
 body{font:15px/1.6 -apple-system,Segoe UI,Roboto,sans-serif;max-width:60rem;
      margin:2rem auto;padding:0 1.2rem;background:#15151a;color:#c9c9d2}
 h1{font-size:1.5rem;color:#f2f2f6;margin-bottom:.2rem}
 h2{font-size:1.05rem;color:#38d6ee;margin-top:2rem;
    border-bottom:1px solid #2c2c38;padding-bottom:.3rem}
 .meta{color:#7e7e8c;font-size:.9rem;margin-bottom:2rem}
 .kv{display:flex;gap:.6rem;padding:.15rem 0}
 .kv b{color:#9a9aa8;font-weight:600;min-width:14rem}
 .avviso{background:#3a2e12;border-left:3px solid #d9a441;
         padding:.5rem .8rem;margin:.4rem 0;border-radius:0 4px 4px 0}
 .errore{background:#3a1a1a;border-left:3px solid #f87171;
         padding:.5rem .8rem;margin:.4rem 0;border-radius:0 4px 4px 0}
 .ok{color:#4ade80}
 .nota{color:#7e7e8c;font-size:.92rem}
 .pre{font:.85rem/1.5 ui-monospace,Menlo,Consolas,monospace;white-space:pre;overflow-x:auto}
</style>
INTESTAZIONE
        printf '<h1>System Toolbox</h1>\n'
        printf '<div class="meta">versione %s &middot; %s &middot; %s &middot; esito: %s</div>\n' \
               "$TB_VERSIONE" "$(date '+%Y-%m-%d %H:%M')" "$(html_escape "$TB_SISTEMA")" "$(esito_testo)"
        while IFS= read -r riga; do
            case "$riga" in
                '## '*)  printf '<h2>%s</h2>\n' "$(html_escape "${riga#\#\# }")" ;;
                '- **'*) local k="${riga#- \*\*}"; k="${k%%\*\**}"
                         local v="${riga#*: }"
                         printf '<div class="kv"><b>%s</b><span>%s</span></div>\n' \
                                "$(html_escape "$k")" "$(html_escape "$v")" ;;
                '> [!] '*) printf '<div class="avviso">%s</div>\n' "$(html_escape "${riga#> [!] }")" ;;
                '> [X] '*) printf '<div class="errore">%s</div>\n' "$(html_escape "${riga#> [X] }")" ;;
                '> [ok] '*) printf '<div class="ok">%s</div>\n' "$(html_escape "${riga#> [ok] }")" ;;
                '    '*) printf '<div class="pre">%s</div>\n' "$(html_escape "${riga#    }")" ;;
                '') printf '\n' ;;
                *)  printf '<div class="nota">%s</div>\n' "$(html_escape "$riga")" ;;
            esac
        done < <(rep_testo)
    } > "$1" 2>/dev/null
}

esito_testo() {
    case "$TB_EXIT" in
        0) echo "nessuna criticita" ;;
        1) echo "avvisi presenti" ;;
        *) echo "criticita rilevate" ;;
    esac
}

# ============================================================
#   MODALITA' JSON
#   Pensata per il consumo da script: monitoraggio, confronto
#   fra due esecuzioni, raccolta su piu' macchine.
#   Non descrive ogni sezione dell'analisi, che non ha una
#   struttura dati: contiene i dati che il motore possiede
#   davvero, cioe' avvisi ed esiti delle operazioni.
# ============================================================
TB_JSON=0
TB_JSON_AVVISI=""
TB_JSON_OPS=""

# Rende un testo sicuro dentro le virgolette di una stringa JSON.
# Lo standard JSON vieta i caratteri di controllo (codici 0-31) in una
# stringa: tabulatore, "a capo" e ritorno carrello diventano \t \n \r,
# gli altri si tolgono. Senza, un nome di file o di dispositivo con un
# "a capo" renderebbe illeggibile tutto il JSON.
json_escape() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//	/\\t}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//[$'\001'-$'\037']/}
    printf '%s' "$s"
}

# Un numero intero per il JSON: un campo vuoto o non numerico
# renderebbe il JSON non valido, quindi in quel caso si scrive 0.
# 10# toglie gli zeri iniziali ("007" non e' un numero JSON valido);
# oltre 18 cifre non e' un valore che lo strumento produca.
json_numero() {
    case "$1" in
        ''|-|*[!0-9-]*|?*-*|???????????????????*) printf '0' ;;
        -*) printf '%s' "$(( -10#${1#-} ))" ;;
        *)  printf '%s' "$(( 10#$1 ))" ;;
    esac
}

json_op_add() {
    # id|nome|esito|byte|durata|errori
    local sep=""
    [ -n "$TB_JSON_OPS" ] && sep=","
    TB_JSON_OPS="${TB_JSON_OPS}${sep}
    {\"id\":\"$(json_escape "$1")\",\"nome\":\"$(json_escape "$2")\",\"esito\":\"$(json_escape "$3")\",\"byte_liberati\":$(json_numero "$4"),\"durata_s\":$(json_numero "$5"),\"errori\":$(json_numero "$6")}"
}

json_avviso_add() {
    local sep=""
    [ -n "$TB_JSON_AVVISI" ] && sep=","
    TB_JSON_AVVISI="${TB_JSON_AVVISI}${sep}\"$(json_escape "$1")\""
}

json_write() {
    [ "$TB_JSON" -eq 1 ] || return 0
    printf '{\n'
    printf '  "versione_strumento": "%s",\n' "$(json_escape "$TB_VERSIONE")"
    printf '  "data": "%s",\n' "$(date '+%Y-%m-%dT%H:%M:%S')"
    printf '  "sistema": "%s",\n' "$(json_escape "$TB_SISTEMA")"
    printf '  "simulazione": %s,\n' "$( [ "$TB_DRYRUN" -eq 1 ] && echo true || echo false )"
    printf '  "esito": %s,\n' "$(json_numero "$TB_EXIT")"
    printf '  "spazio_libero_byte": %s,\n' "$(json_numero "$(free_space_bytes)")"
    printf '  "avvisi": [%s],\n' "$TB_JSON_AVVISI"
    printf '  "operazioni": [%s\n  ]\n' "$TB_JSON_OPS"
    printf '}\n'
}

# ============================================================
#   CONFRONTO CON L'ESECUZIONE PRECEDENTE
#   Si tiene uno storico minimo in un file di testo: una riga
#   per esecuzione. Niente da analizzare, niente dipendenze.
# ============================================================
TB_STORICO=""

storico_init() { TB_STORICO="$1"; }

storico_scrivi() {
    [ -z "$TB_STORICO" ] && return 0
    printf '%s|%s|%s\n' "$(date '+%s')" "$(free_space_bytes)" "${1:-0}" >> "$TB_STORICO" 2>/dev/null
    # Non serve tenere piu' di 200 righe.
    local n; n=$(wc -l < "$TB_STORICO" 2>/dev/null | tr -d ' ')
    case "$n" in ''|*[!0-9]*) return 0 ;; esac
    if [ "$n" -gt 200 ]; then
        tail -100 "$TB_STORICO" > "$TB_STORICO.tmp" 2>/dev/null && mv "$TB_STORICO.tmp" "$TB_STORICO" 2>/dev/null
    fi
    return 0
}

# Restituisce "giorni|delta_byte|avvisi_allora" della voce piu'
# vecchia entro gli ultimi 30 giorni, oppure niente.
storico_confronta() {
    [ -z "$TB_STORICO" ] || [ ! -f "$TB_STORICO" ] && return 0
    local ora limite riga t sp av
    ora=$(date '+%s')
    limite=$(( ora - 2592000 ))
    while IFS='|' read -r t sp av; do
        case "$t" in ''|*[!0-9]*) continue ;; esac
        [ "$t" -lt "$limite" ] && continue
        [ $(( ora - t )) -lt 3600 ] && continue    # troppo recente
        printf '%s|%s|%s\n' $(( (ora - t) / 86400 )) $(( $(free_space_bytes) - sp )) "$av"
        return 0
    done < "$TB_STORICO"
    return 0
}

# Elenco "app_escluse" della configurazione, un nome per riga.
app_escluse_elenco() {
    printf '%s\n' "$CFG_app_escluse" | tr ', ' '\n\n' | grep -v '^$'
    return 0
}

# ============================================================
#   NOVITA' RISPETTO ALL'ANALISI PRECEDENTE
#   Gli avvisi dell'ultima analisi restano in logs/avvisi.txt.
#   Cosi' l'analisi puo' dire cosa e' COMPARSO di nuovo, e
#   l'esecuzione automatica puo' avvisare solo quando qualcosa
#   e' peggiorato, invece di ripetere ogni volta le stesse cose.
# ============================================================
# Un file per tipo di analisi: la rapida controlla meno cose, e
# confrontata con una completa farebbe sembrare "risolto" tutto
# cio' che semplicemente non guarda.
TB_AVVISI_MODO="completa"
avvisi_file() {
    [ -n "$TB_STORICO" ] || return 1
    printf '%s/avvisi-%s.txt' "$(dirname "$TB_STORICO")" "$TB_AVVISI_MODO"
}

# I numeri cambiano fra un'analisi e l'altra (disco al 91%, poi
# al 92%): per riconoscere lo stesso avviso si confronta il
# testo con le cifre sostituite da #.
avviso_chiave() { printf '%s\n' "$1" | sed 's/[0-9][0-9.,]*/#/g'; }

# avvisi_nuovi "<avvisi attuali, uno per riga>"
# Stampa quelli assenti nell'analisi precedente. Alla prima
# analisi non stampa niente: senza un termine di confronto,
# tutto sembrerebbe nuovo.
avvisi_nuovi() {
    local f a k
    f=$(avvisi_file) || return 0
    [ -f "$f" ] || return 0
    printf '%s\n' "$1" | while IFS= read -r a; do
        [ -z "$a" ] && continue
        k=$(avviso_chiave "$a")
        grep -qxF -- "$k" "$f" 2>/dev/null || printf '%s\n' "$a"
    done
    return 0
}

# Quanti avvisi dell'analisi precedente non ci sono piu'.
avvisi_risolti() {
    local f k chiavi n=0
    f=$(avvisi_file) || { echo 0; return 0; }
    [ -f "$f" ] || { echo 0; return 0; }
    chiavi=$(printf '%s\n' "$1" | while IFS= read -r k; do [ -n "$k" ] && avviso_chiave "$k"; done)
    while IFS= read -r k; do
        [ -z "$k" ] && continue
        printf '%s\n' "$chiavi" | grep -qxF -- "$k" || n=$((n + 1))
    done < "$f"
    echo "$n"
}

avvisi_salva() {
    local f a
    f=$(avvisi_file) || return 0
    printf '%s\n' "$1" | while IFS= read -r a; do
        [ -n "$a" ] && avviso_chiave "$a"
    done > "$f" 2>/dev/null
    return 0
}

# ============================================================
#   STORICO DELLA SALUTE DEI DISCHI
#   Una riga per disco e per analisi in logs/smart.txt:
#     epoch|disco|stato|usura%|errori
#   (- dove il dato non c'e'). Lo stato SMART dice "va bene o
#   no" in quel momento; e' l'andamento che avvisa per tempo.
# ============================================================
smart_file() {
    [ -n "$TB_STORICO" ] || return 1
    printf '%s/smart.txt' "$(dirname "$TB_STORICO")"
}

# smart_confronto <disco> <stato> <usura|-> <errori|->
# Confronta con l'ultima registrazione dello stesso disco e poi
# registra quella attuale. Stampa:
#   prima|<giorni>        se esiste una registrazione precedente
#   peggio|<descrizione>  per ogni peggioramento
smart_confronto() {
    local disco="$1" stato="$2" usura="${3:--}" err="${4:--}" f prec
    local t d sp up ep giorni
    f=$(smart_file) || return 0
    case "$usura" in ''|*[!0-9]*) usura="-" ;; esac
    case "$err"   in ''|*[!0-9]*) err="-" ;; esac
    if [ -f "$f" ]; then
        prec=$(awk -F'|' -v d="$disco" '$2 == d { r = $0 } END { if (r != "") print r }' "$f")
        if [ -n "$prec" ]; then
            IFS='|' read -r t d sp up ep <<FINESMART
$prec
FINESMART
            case "$t" in ''|*[!0-9]*) t=$(date +%s) ;; esac
            giorni=$(( ($(date +%s) - t) / 86400 ))
            printf 'prima|%s\n' "$giorni"
            if [ "$usura" != "-" ] && [ "$up" != "-" ] && [ $(( usura - up )) -ge 5 ]; then
                printf 'peggio|usura salita dal %s%% al %s%%\n' "$up" "$usura"
            fi
            if [ "$err" != "-" ] && [ "$ep" != "-" ] && [ "$err" -gt "$ep" ]; then
                printf 'peggio|%s nuovi errori registrati dal disco\n' $(( err - ep ))
            fi
        fi
    fi
    printf '%s|%s|%s|%s|%s\n' "$(date +%s)" "$disco" "$stato" "$usura" "$err" >> "$f" 2>/dev/null
    local n; n=$(wc -l < "$f" 2>/dev/null | tr -d ' ')
    case "$n" in ''|*[!0-9]*) n=0 ;; esac
    if [ "$n" -gt 400 ]; then
        tail -200 "$f" > "$f.tmp" 2>/dev/null && mv "$f.tmp" "$f" 2>/dev/null
    fi
    return 0
}

# ============================================================
#   CARTELLE E FILE PIU' GRANDI
#   Sola lettura, con un tempo massimo: su una cartella
#   personale di centinaia di GB attraversare tutto puo'
#   richiedere minuti. Alla scadenza si mostra cio' che e'
#   stato misurato, dichiarandolo parziale.
#   Restano sullo stesso disco (-x / -xdev): un disco esterno o
#   una cartella di rete montata dentro la home non contano.
# ============================================================

# grandi_cartelle <dir> <secondi>
# Prima riga: "parziale|0" oppure "parziale|1". Poi
# "kb<TAB>percorso" dei figli diretti, dal piu' grande.
grandi_cartelle() {
    local dir="$1" secondi="${2:-20}" dir_tmp tmp pid i=0 parziale=0 sorgente
    dir_tmp=$(mktemp -d "${TMPDIR:-/tmp}/tb_grandi.XXXXXXXX" 2>/dev/null) || { echo "parziale|1"; return 0; }
    tmp="$dir_tmp/du"
    ( du -x -k -d 1 -- "$dir" > "$tmp.parziale" 2>/dev/null; mv "$tmp.parziale" "$tmp.fatto" 2>/dev/null ) &
    pid=$!
    while [ ! -f "$tmp.fatto" ] && kill -0 "$pid" 2>/dev/null && [ "$i" -lt $(( secondi * 10 )) ]; do
        sleep 0.1
        i=$(( i + 1 ))
    done
    sorgente="$tmp.fatto"
    if [ ! -f "$tmp.fatto" ]; then
        kill "$pid" 2>/dev/null
        parziale=1
        sorgente="$tmp.parziale"
    fi
    wait "$pid" 2>/dev/null
    echo "parziale|$parziale"
    [ -f "$sorgente" ] && awk -F '\t' -v o="$dir" '$2 != o' "$sorgente" | sort -rn
    rm -rf "$dir_tmp" 2>/dev/null
    return 0
}

# grandi_file <dir> <secondi> <soglia_mb>
# Prima riga "parziale|0/1", poi "kb<TAB>percorso" dei file oltre
# la soglia, dal piu' grande. find scrive man mano che trova:
# anche se il tempo scade, i file gia' trovati sono validi.
grandi_file() {
    local dir="$1" secondi="${2:-20}" soglia="${3:-100}" dir_tmp parziale=0 rc=0 f
    dir_tmp=$(mktemp -d "${TMPDIR:-/tmp}/tb_grandi.XXXXXXXX" 2>/dev/null) || { echo "parziale|1"; return 0; }
    run_timeout "$secondi" find "$dir" -xdev -type f -size +"${soglia}"M > "$dir_tmp/trovati" 2>/dev/null || rc=$?
    # find esce con 1 anche solo per una cartella non leggibile, cosa
    # normale in una home: e' parziale solo se l'ha fermato il tempo
    # (124 da timeout, 143 o 137 se terminato da un segnale).
    case "$rc" in 124|137|143) parziale=1 ;; esac
    echo "parziale|$parziale"
    head -300 "$dir_tmp/trovati" | while IFS= read -r f; do
        [ -f "$f" ] && du -k -- "$f" 2>/dev/null
    done | sort -rn
    rm -rf "$dir_tmp" 2>/dev/null
    return 0
}

# Accorcia un percorso della home in ~/...
# shellcheck disable=SC2088  # "~/" e' testo da mostrare, non un percorso
percorso_breve() {
    case "$1" in
        "$TB_HOME"/*) printf '~/%s' "${1#"$TB_HOME"/}" ;;
        *) printf '%s' "$1" ;;
    esac
}
