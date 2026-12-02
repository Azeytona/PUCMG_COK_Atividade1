ARG PYTHON_VERSION=3.12
FROM python:${PYTHON_VERSION}-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    FLASK_APP=run.py

WORKDIR /app

COPY src/guess_game/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY src/guess_game/ .

EXPOSE 5000
CMD ["flask", "run", "--host=0.0.0.0", "--port=5000"]