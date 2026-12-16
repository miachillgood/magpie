FROM python:3.13-slim
RUN pip install --no-cache-dir gunicorn==23.0.0 && useradd -m magpie && mkdir /data && chown magpie /data
WORKDIR /app
COPY app.py moderate.py /app/
USER magpie
ENV MAGPIE_DB=/data/packs.sqlite3
EXPOSE 8787
CMD ["gunicorn", "--bind", "0.0.0.0:8787", "--workers", "2", "--timeout", "30", "app:app"]
