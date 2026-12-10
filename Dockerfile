# Web application image: Python + Django + psycopg2
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

EXPOSE 8000

# benchmark.py checks the database, creates Django's login tables, gives every demo user a login,
# opens the pages of both panels and then keeps the site running
CMD ["python", "benchmark.py", "--host", "0.0.0.0", "--no-install", "--no-browser"]
