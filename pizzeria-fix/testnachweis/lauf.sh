#!/bin/bash
# Aufruf: lauf.sh <lauf-nr> <dateiname unter test/>
export CLOUDSDK_PYTHON="$LOCALAPPDATA/Google/Cloud SDK/google-cloud-sdk/platform/bundledpython/python.exe"
S="$(cd "$(dirname "$0")" && pwd)"
P=daeng-banlar01-x4q9; N=$1; D=$2; LOG="$S/lauf_$N.txt"
BQ="bq query --project_id=$P --location=europe-west6 --use_legacy_sql=false"
F() { grep -v -i "urllib3\|warnings.warn\|Waiting on"; }
{
echo "### Lauf $N, Datei test/$D, Start $(TZ=Europe/Zurich date '+%H:%M:%S')"
gcloud workflows run pizzeria-pipeline --project=$P --location=europe-west6 \
  --data="{\"dataset\":\"pizzeria_dwh_test\",\"datei\":\"gs://$P-raw/test/$D\"}" --format=json 2>/dev/null \
 | "$CLOUDSDK_PYTHON" -c "
import json,sys; e=json.load(sys.stdin)
print('Execution:', e['name'].split('/')[-1]); print('Status:', e['state'])
print('Start/Ende (UTC):', e.get('startTime'), e.get('endTime'))
if e.get('error'): print('Fehler:', e['error'].get('payload','')[:1500])
if e.get('result'): print('Ergebnis:', e['result'][:600])"
echo "--- Dry-Run Nachweis:"; $BQ --dry_run < "$S/nachweis.sql" 2>&1 | F
$BQ --dry_run < "$S/stand_beide.sql" 2>&1 | F
echo "--- Importpruefung / pruefungen():"; $BQ --max_rows=50 < "$S/nachweis.sql" 2>&1 | F
echo "--- Pruefsummen:"; $BQ < "$S/stand_beide.sql" 2>&1 | F
} > "$LOG" 2>&1
cat "$LOG"
