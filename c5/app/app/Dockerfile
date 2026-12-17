FROM python:3.12-alpine
RUN apk upgrade --no-cache
# the root filesystem is read only, so stop python trying to write .pyc files (it floods the audit log)
ENV PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
USER 1000
EXPOSE 5000
HEALTHCHECK CMD wget -q -O /dev/null http://localhost:5000/health || exit 1
CMD ["gunicorn", "-b", "0.0.0.0:5000", "app:app"]
