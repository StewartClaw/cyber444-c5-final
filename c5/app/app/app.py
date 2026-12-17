from flask import Flask
import psycopg

app = Flask(__name__)
password = open("/run/secrets/db_password").read().strip()


@app.route("/")
def index():
    with psycopg.connect(host="db", dbname="c5", user="c5", password=password) as conn:
        version = conn.execute("select version()").fetchone()[0]
    return "c5 app is up, the database says: " + version + "\n"


@app.route("/health")
def health():
    return "ok\n"
