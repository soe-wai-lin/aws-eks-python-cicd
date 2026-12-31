import os
from flask import Flask, jsonify

app = Flask(__name__)

@app.get("/")
def index():
    return jsonify(
        service="python-api",
        message="Hello from Flask on Amazon EKS!",
        environment=os.getenv("APP_ENV", "local"),
        version=os.getenv("APP_VERSION", "dev"),
    )

@app.get("/healthz")
def health():
    return jsonify(status="ok"), 200

@app.get("/readyz")
def ready():
    # Add dependency checks here (database, queue, etc.) when required.
    return jsonify(status="ready"), 200

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8080")))
