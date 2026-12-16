FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    DATA_DIR=/data

# Utilisateur non-root ; /data est créé et possédé par lui AVANT de devenir un volume.
RUN useradd --system --uid 1000 --create-home charles \
 && mkdir /data && chown charles /data

WORKDIR /srv
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY app app
COPY scripts scripts

USER charles
VOLUME /data
EXPOSE 8000

# Un seul worker : le rate limiting est en mémoire. Pas d'access log (pas d'IP dans les logs).
CMD ["uvicorn", "app.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
