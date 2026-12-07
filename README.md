# Utility DJI Avata 2

Strumenti per Windows (PowerShell, nessuna installazione) per importare, catalogare e stabilizzare
i video del **DJI Avata 2** (e dell'**Osmo Pocket 3**).

Tutti gli strumenti **copiano soltanto**: dal drone non viene mai cancellato niente, e sul PC gli
originali finiscono al massimo nel Cestino, sempre dopo una conferma.

## DJI Import Studio (l'app principale)

`DJI Import Studio/DJI Import Studio.ps1` — app con interfaccia grafica (WPF).

1. Apri l'app e collega il drone via USB (oppure inserisci la scheda SD).
2. L'app riconosce da sola l'unità con la cartella `DCIM` e mostra i **voli** trovati: clip dello stesso
   giorno senza pause di oltre 45 minuti.
3. Premi **Importa**: i file nuovi vengono copiati in
   `S:\Video DJI\AAAA-MM-GG Volo HHhMM\Avata 2\` (oppure `\Osmo Pocket 3\`).
4. Alla fine propone di **stabilizzare con Gyroflow** (solo Avata 2) usando il preset incluso, e poi di
   spostare gli originali non stabilizzati nel Cestino.

I file già importati non vengono ricopiati: l'app li riconosce anche se nel frattempo li hai
stabilizzati (`..._stabilized.mp4`), spostati o cancellati, grazie al registro `registro_import.csv`.

Per avviarla senza la finestra di PowerShell usa `Avvia DJI Import Studio.vbs` (puoi crearne un
collegamento sul Desktop).

## Altri strumenti

| Cartella | Script | A cosa serve |
|---|---|---|
| `Pulisci originali stabilizzati` | `PulisciOriginaliDJI.bat` | Trova gli originali che hanno accanto la versione `_stabilized` e li sposta nel Cestino. Salta i file usati nei progetti DaVinci Resolve e gli stabilizzati sospetti (render interrotti). |
| `Importa e organizza` | `ImportaAvata.bat` | Importatore precedente: resta in ascolto del collegamento USB (`-Sorveglia`) e chiede il luogo di ogni giornata (`AAAA-MM-GG Luogo\Avata 2`). |
| `Importa e organizza` | `Stabilizza.bat` | Stabilizza con Gyroflow tutte le clip Avata 2 che non hanno ancora la versione `_stabilized`. |
| — | `Gyroflow preset.gyroflow` | Preset di stabilizzazione Avata 2: 4K 16:9, H.265 150 Mbps, smoothness 0.5. |

## Requisiti

- Windows 10/11 con Windows PowerShell 5.1 (già incluso).
- Il drone deve comparire in Esplora file come **unità disco** (es. `I:`), non come dispositivo multimediale.
- Per la stabilizzazione: [Gyroflow](https://gyroflow.xyz) installato (Microsoft Store o installer).

## Configurazione

I percorsi predefiniti si cambiano con i parametri degli script, ad esempio:

```powershell
.\DJI` Import` Studio\DJI` Import` Studio.ps1 -Destinazione 'D:\Video\Drone'
```

I file `.vbs` contengono il percorso completo dello script (`S:\Utility DJI Avata 2\...`):
modificalo se metti la cartella altrove.

Registri e log (`*.csv`, `*.log`) vengono creati accanto agli script e non fanno parte del repository.
