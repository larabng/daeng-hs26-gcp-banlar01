FROM python:3.12-slim

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .

# dbt build: Modelle und Tests in Abhängigkeitsreihenfolge. Ein fehlgeschlagener Test beendet den Job
# mit Exit-Code ungleich null; darauf bauen Workflow und Alarm.
CMD ["dbt", "build", "--profiles-dir", ".", "--target", "prod"]
